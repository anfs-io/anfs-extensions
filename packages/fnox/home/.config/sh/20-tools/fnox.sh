# fnox.sh — fnox owns this machine's tool secrets; tools get them on demand, never from the shell's
# environment (anfs/fnox, ADR anfs-001). Portable: bash 5.2 and zsh. See this package's AGENTS.md.
#
# 1. The global config fnox reads is generated: $XDG_STATE_HOME/fnox/config.toml imports the
#    shipped ~/.config/fnox/config.toml, every other ~/.config/fnox/*.toml (the person's values
#    file, secrets.toml, from their source's layer of this package), then every
#    $XDG_STATE_HOME/fnox/imports.d/*.toml (what a tool generates: vsm's providers, vsm.toml).
#    fnox's `import` takes explicit paths only, hence the list. Rewritten only when the list changes; a shell start costs a glob
#    and a read, no fnox. FNOX_CONFIG_DIR points fnox there, and FNOX_DAEMON_SOCKET_DIR gives the
#    daemons started with that config their own sockets: a daemon resolves with the global config
#    it was started with, so one started without FNOX_CONFIG_DIR must not answer these shells.
#
# 2. fnox_wrap <command> <VAR>... makes <command> a function that resolves each VAR with fnox
#    and runs the command with them exported to it alone:
#
#      gh() -> resolve GH_TOKEN -> ( export GH_TOKEN=...; <next> "$@" )
#
#    <next> is the function <command> was before (copied as _fnox_next_<command>), else
#    `command <command>`. Not `fnox exec -- <next>`: exec runs a program, not a shell function,
#    and its status cannot tell "fnox failed" from "the command failed".
#
#    A per-command value: for `pi` and ANTHROPIC_API_KEY, the wrapper gets PI__ANTHROPIC_API_KEY
#    when a file declares it, else ANTHROPIC_API_KEY, and exports it as ANTHROPIC_API_KEY. The
#    command is upper-cased, every other character `_` (claude-code: CLAUDE_CODE__). The most
#    specific scope wins first (a project's fnox.toml over the person's files), then the prefix
#    within a scope: one `fnox list --sources` per call says which file declares each name.
#
#    A VAR no config declares is skipped quietly (the command runs as if unwrapped); one that is
#    declared but does not resolve warns once per shell and the command runs without it. Without
#    fnox on PATH at call time the command runs unwrapped. Wrapping again adds the VARs it does
#    not have yet: two packages can each give one command a variable. `fnox_wrap <cmd> --own ...`
#    (meta.fnox.own): only <CMD>__<VAR> counts for it, never the shared <VAR>.
#
#    In a session agm started (ANFS_AGM_SESSION_NAME), or where ANFS_FNOX_WRAP_TIMEOUT is set, fnox
#    is bounded and never prompts: a store that does not answer is said, and the command starts.
#
# 3. The declared wraps: a package lists what its command reads in its package.yml,
#      meta: { fnox: { wrap: { pi: [ANTHROPIC_API_KEY, NVIDIA_API_KEY] } } }
#    and this package's install.sh (a ppm callback) keeps $XDG_STATE_HOME/fnox/wraps from every
#    installed package, one `<command> <VAR>...` line each. Here, each line is a fnox_wrap, for a
#    command found at shell start. No YAML at shell start: the file is read with builtins.
#
#    Then anfs_hook_run --once fnox.loaded: a handler added to fnox.loaded (a person's
#    own wraps, in 90-local) is called whichever loads first. Without this package it never runs.
#
# 4. fnox's prompt hook (`fnox activate $ANFS_CLI_SHELL`), its completion and fconf, at the end. fnox
#    comes from mise, activated in 00-env/, which every rc loads before this band.
#
# The guard on 1-3 is this package's shipped config, not `command -v fnox`: fnox_wrap asks for
# fnox at call time.

[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/fnox/config.toml" ] || return 0

# Write $XDG_STATE_HOME/fnox/config.toml when the files it imports changed; export fnox's dirs
_fnox_state_config() {
  [ -z "${ZSH_VERSION-}" ] || { emulate -L zsh; setopt null_glob; }
  local src="${XDG_CONFIG_HOME:-$HOME/.config}/fnox" dir="${XDG_STATE_HOME:-$HOME/.local/state}/fnox"
  local f q imports='' nl='
'
  for f in "$src/config.toml" "$src"/*.toml "$dir"/imports.d/*.toml; do
    case $f in "$src/config.toml") [ -z "$imports" ] || continue ;; esac
    [ -f "$f" ] || continue   # a dangling link: fnox fails on a missing import
    q=${f//\\/\\\\}
    q=${q//\"/\\\"}
    imports="$imports  \"$q\",$nl"
  done
  local body="# Generated at shell start by anfs/fnox's ~/.config/sh/20-tools/fnox.sh: do not edit.
# fnox's global config (FNOX_CONFIG_DIR): ~/.config/fnox/config.toml, your values file
# ~/.config/fnox/secrets.toml, then what tools generate in imports.d/ (vsm's providers).
# Change those; this list follows them.
import = [
$imports]"
  if [ ! -f "$dir/config.toml" ] || [ "$(< "$dir/config.toml")" != "$body" ]; then
    mkdir -p "$dir" &&
      printf '%s\n' "$body" > "$dir/config.toml.$$" &&
      mv -f "$dir/config.toml.$$" "$dir/config.toml" ||
      { echo "fnox: could not write $dir/config.toml" >&2; return 1; }
  fi
  export FNOX_CONFIG_DIR="$dir" FNOX_DAEMON_SOCKET_DIR="$dir/daemon"
}

fnox_wrap() {
  [ -z "${ZSH_VERSION-}" ] || emulate -L zsh
  local cmd=${1-} def var vars='' pre old own='' was=''
  if [ $# -lt 2 ]; then
    echo "usage: fnox_wrap <command> [--own] <VAR>..." >&2
    return 2
  fi
  shift
  case $cmd in
    '' | -* | *[!A-Za-z0-9_.-]*) echo "fnox_wrap: '$cmd' is not a command name" >&2; return 2 ;;
  esac
  # --own: the command takes only a value declared for it (<CMD>__<VAR>), never the shared one
  if [ "${1-}" = --own ]; then own=--own; shift; fi
  [ $# -gt 0 ] || { echo "usage: fnox_wrap <command> [--own] <VAR>..." >&2; return 2; }
  for var in "$@"; do
    case $var in
      '' | [0-9]* | *[!A-Za-z0-9_]*) echo "fnox_wrap: '$var' is not a variable name" >&2; return 2 ;;
    esac
  done
  # The prefix: the command upper-cased, every other character `_` (each shell's own syntax)
  if [ -n "${ZSH_VERSION-}" ]; then eval 'pre=${(U)cmd}'; else eval 'pre=${cmd^^}'; fi
  pre=${pre//[!A-Z0-9]/_}
  # Only a function has a definition to read: `$(…)` forks, so not for a plain command (shell start)
  def=''
  if typeset -f "$cmd" >/dev/null 2>&1; then def=$(typeset -f "$cmd"); fi
  case $def in
    *_fnox_wrap_run*)
      # Wrapped already: keep its VARs (`_fnox_wrap_run <cmd> <prefix> [--own] <VAR>... --`), add the new
      old=${def#*_fnox_wrap_run }
      old=${old%% -- *}
      old=${old#* }
      old=" ${old#* } "
      case $old in ' --own '*) own=--own was=--own; old=" ${old# --own } " ;; esac
      vars=$old
      ;;
    '') eval "function _fnox_next_$cmd { command $cmd \"\$@\"; }" ;;
    *) eval "$(printf '%s\n' "$def" | sed "1s/^$cmd /_fnox_next_$cmd /")" ;;
  esac
  for var in "$@"; do
    case " $vars " in *" $var "*) ;; *) vars="$vars $var" ;; esac
  done
  [ "$vars" != "${old-}" ] || [ "$own" != "$was" ] || return 0
  # `function` keeps an alias of the same name from expanding in the definition
  eval "function $cmd { _fnox_wrap_run $cmd $pre${own:+ $own}$vars -- \"\$@\"; }"
}

# What the config here declares, one `<name> <scope>` line per secret, from `fnox list --sources`
# on stdin.
# The scope ranks the file that declares it: 0 for the generated global config and what it imports
# (the person's files, other sources', imports.d/), else the length of the project directory's
# path (fnox.toml, .config/fnox.toml, fnox.local.toml), so a nearer directory ranks higher.
_fnox_wrap_declared() {
    awk -v gen="${FNOX_CONFIG_DIR-}/config.toml" '
      BEGIN {
        global[gen] = 1
        while ((getline l < gen) > 0)
          if (l ~ /^  ".*",$/) {
            l = substr(l, 4, length(l) - 5); gsub(/\\"/, "\"", l); gsub(/\\\\/, "\\", l)
            global[l] = 1
          }
      }
      NR == 1 { col = index($0, "Source File"); next }
      $1 !~ /^[A-Za-z_][A-Za-z0-9_]*$/ { next }
      {
        rank = 0
        if (col) {
          src = substr($0, col)
          if (match(src, /\.toml( |$)/)) src = substr(src, 1, RSTART + 4)
          if (!(src in global)) {
            sub(/\/[^\/]*$/, "", src); sub(/\/\.config$/, "", src)
            rank = length(src) + 1
          }
        }
        print $1, rank
      }'
}

# How long a wrapped command waits for fnox, in seconds, into _fw_limit; empty: as long as it takes.
# A session agm started (ANFS_AGM_SESSION_NAME: launched from the ui, or for an agent) has nobody
# at its terminal to approve or unlock the secrets store, so there it is bounded:
# ANFS_FNOX_WRAP_TIMEOUT (default 10; 0: unbounded), and fnox never prompts (--non-interactive).
# ANFS_FNOX_WRAP_TIMEOUT set in any shell bounds it there too.
_fnox_wrap_limit() {
  _fw_limit=${ANFS_FNOX_WRAP_TIMEOUT-}
  if [ -z "$_fw_limit" ] && [ -n "${ANFS_AGM_SESSION_NAME-}" ]; then _fw_limit=10; fi
  case $_fw_limit in '' | 0 | *[!0-9]*) _fw_limit='' ;; esac
}

# fnox, with nothing to read on stdin; within _fw_limit seconds when it is set: fnox's own deadline
# (get --timeout), and a watcher that ends a fnox still running 2s past it (status 143)
_fnox_wrap_fnox() {
  if [ -z "${_fw_limit-}" ]; then
    command fnox "$@"
    return
  fi
  (
    command fnox --non-interactive "$@" </dev/null &
    _fw_p=$!
    # the watcher's stdout is not the caller's pipe, so a command substitution never waits for it
    ( trap 'kill "$_fw_s" 2>/dev/null; exit 0' TERM
      sleep "$((_fw_limit + 2))" & _fw_s=$!
      wait "$_fw_s"
      kill "$_fw_p" 2>/dev/null ) >/dev/null 2>&1 </dev/null &
    _fw_w=$!
    wait "$_fw_p"
    _fw_rc=$?
    kill "$_fw_w" 2>/dev/null
    exit "$_fw_rc"
  )
}

# _fnox_wrap_run <command> <prefix> [--own] <VAR>... -- <args>: what a wrapped command runs.
# --own: only <prefix>__<VAR> counts, the value the person declared for this command; a shared
# <VAR> is never fetched for it (a harness that signs in by subscription asks for no API key).
# A function the wrapper chains to (a package's, defined before this file) can tell it runs under
# the wrapper with at least one value exported: $_fnox_wrapping is the command's name there, set in
# the subshell only. anfs/opencode's starts its background service so.
_fnox_wrap_run() {
  [ -z "${ZSH_VERSION-}" ] || emulate -L zsh
  local _fw_cmd=$1 _fw_pre=$2 _fw_var _fw_name _fw_val _fw_rv _fw_rp _fw_decl='' _fw_own='' _fw_nl='
'
  local _fw_limit='' _fw_stuck='' _fw_rc _fw_t
  local -a _fw_env=() _fw_get=()
  shift 2
  if [ "${1-}" = --own ]; then _fw_own=1; shift; fi
  _fnox_wrap_limit
  [ -z "$_fw_limit" ] || _fw_get=(--timeout "$_fw_limit")
  if command -v fnox >/dev/null 2>&1; then
    _fw_decl=$(_fnox_wrap_fnox --no-color list --sources 2>/dev/null)
    # past the deadline listing what is declared: fnox is not answering; nothing is asked of it
    [ "$?" -ne 143 ] || _fw_stuck=' (listing them)'
    _fw_decl="$_fw_nl$(printf '%s\n' "$_fw_decl" | _fnox_wrap_declared)$_fw_nl"
  fi
  while [ $# -gt 0 ] && [ "$1" != -- ]; do
    _fw_var=$1
    shift
    # Each name's scope, or nothing when no file declares it
    _fw_rv='' _fw_rp=''
    if [ -z "$_fw_own" ]; then
      case $_fw_decl in *"$_fw_nl$_fw_var "*)
        _fw_rv=${_fw_decl#*"$_fw_nl$_fw_var "}; _fw_rv=${_fw_rv%%"$_fw_nl"*} ;;
      esac
    fi
    case $_fw_decl in *"$_fw_nl${_fw_pre}__$_fw_var "*)
      _fw_rp=${_fw_decl#*"$_fw_nl${_fw_pre}__$_fw_var "}; _fw_rp=${_fw_rp%%"$_fw_nl"*} ;;
    esac
    # The nearer scope wins; within one scope, the prefixed name
    if [ -n "$_fw_rp" ] && { [ -z "$_fw_rv" ] || [ "$_fw_rp" -ge "$_fw_rv" ]; }; then
      _fw_name=${_fw_pre}__$_fw_var
    elif [ -n "$_fw_rv" ]; then
      _fw_name=$_fw_var
    else
      continue
    fi
    # the store did not answer: the rest are not asked for, and said at the end
    if [ -n "$_fw_stuck" ]; then
      _fw_stuck="$_fw_stuck $_fw_name"
      continue
    fi
    _fw_t=$SECONDS
    _fw_val=$(_fnox_wrap_fnox --if-missing error get "${_fw_get[@]}" "$_fw_name" 2>/dev/null)
    _fw_rc=$?
    if [ "$_fw_rc" -eq 0 ]; then
      _fw_env+=("$_fw_var=$_fw_val")
      continue
    fi
    # past the deadline (fnox's, or the watcher's): the store is not answering
    if [ -n "$_fw_limit" ] && { [ "$_fw_rc" -eq 143 ] || [ $((SECONDS - _fw_t)) -ge "$_fw_limit" ]; }; then
      _fw_stuck=" $_fw_name"
      continue
    fi
    case " ${_fnox_wrap_warned-} " in
      *" $_fw_cmd:$_fw_name "*) ;;
      *)
        _fnox_wrap_warned="${_fnox_wrap_warned-} $_fw_cmd:$_fw_name"
        if [ "$_fw_name" = "$_fw_var" ]; then
          echo "fnox: $_fw_var did not resolve; $_fw_cmd runs without it (fnox check says why)" >&2
        else
          echo "fnox: $_fw_name did not resolve; $_fw_cmd runs without $_fw_var (fnox check says why)" >&2
        fi
        ;;
    esac
  done
  shift
  if [ -n "$_fw_stuck" ]; then
    [ "$_fw_stuck" != ' (listing them)' ] || _fw_stuck=' its secrets'
    echo "fnox: the secrets store did not answer within ${_fw_limit}s; $_fw_cmd starts without$_fw_stuck (an approval or unlock may be waiting on this computer's screen; fnox check says why)" >&2
  fi
  _fw_val=''
  if [ ${#_fw_env[@]} -eq 0 ]; then
    "_fnox_next_$_fw_cmd" "$@"
  else
    # A subshell: the values reach the command, and never this shell's environment
    ( export "${_fw_env[@]}"; unset _fw_env; _fnox_wrapping=$_fw_cmd; "_fnox_next_$_fw_cmd" "$@" )
  fi
}

# Wrap what the installed packages declare (meta.fnox.wrap): $XDG_STATE_HOME/fnox/wraps, one
# `<command> <VAR>...` line each, kept by this package's install.sh. Builtins only. A command not
# found now is left alone: installing it later needs only a new shell.
_fnox_wraps_load() {
  local f="${XDG_STATE_HOME:-$HOME/.local/state}/fnox/wraps" cmd vars
  [ -f "$f" ] || return 0
  # zsh does not glob an expansion; bash does, so no globbing in here (`local -`)
  if [ -n "${ZSH_VERSION-}" ]; then emulate -L zsh; else local -; set -f; fi
  while IFS=' ' read -r cmd vars || [ -n "$cmd" ]; do
    case $cmd in '' | '#'*) continue ;; esac
    [ -n "$vars" ] && command -v "$cmd" >/dev/null 2>&1 || continue
    if [ -n "${ZSH_VERSION-}" ]; then eval 'fnox_wrap "$cmd" ${=vars}'; else fnox_wrap "$cmd" $vars; fi
  done < "$f"
}

_fnox_state_config
_fnox_wraps_load
if command -v anfs_hook_run >/dev/null 2>&1; then
  anfs_hook_run --once fnox.loaded
fi

# Not without an rc's ANFS_CLI_SHELL (a script that sources this file alone)
if [ -n "${ANFS_CLI_SHELL:-}" ] && command -v fnox >/dev/null 2>&1; then
  eval "$(fnox activate "$ANFS_CLI_SHELL")"
  anfs_complete fnox
fi

fconf() {
  local dir=$XDG_CONFIG_HOME/fnox file="config.toml" ext="toml"
  load_conf "$@"
}
