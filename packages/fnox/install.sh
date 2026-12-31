# fnox
#
# Keeps $XDG_STATE_HOME/fnox/wraps, the commands fnox.sh wraps at shell start, from every installed
# package's `meta.fnox.wrap` (AGENTS.md, "Declared wraps"):
#
#   meta:
#     fnox:
#       wrap:
#         pi: [ANTHROPIC_API_KEY, NVIDIA_API_KEY, OPENAI_API_KEY]
#       own: [opencode]      # these take only <CMD>__<VAR>, the value the person declares for them
#
# fnox listens to ppm (lib/anfs/callbacks.sh): after every install or remove run it rebuilds the
# file from every installed package, so a package's declaration comes and goes with the package.
# The rebuild lives here, not in fnox.sh, so a shell start pays nothing for it. fnox itself is
# declared in .config/mise and installed by ppm.

# Installing fnox wraps what is installed already. The callback runs again at the end of this run,
# with every package it installed in place.
post_install() {
  anfs_callback_register ppm "$_PPM_CURRENT_PACKAGE" fnox_ppm_changed
  fnox_wraps_build || ppm_fail "anfs/fnox could not write its wraps file (above)" || true
}

# ppm drops this package's registration itself. What this package wrote in $XDG_STATE_HOME/fnox
# goes with it: the wraps file, the generated config.toml (fnox.sh), the daemon's socket directory
# (fnox.sh points FNOX_DAEMON_SOCKET_DIR there; a daemon listening there is stopped first). What
# others write stays: imports.d/'s files are tools' (vsm's vsm.toml), anything else is fnox's own
# (its audit log); imports.d/ and the directory go only when empty.
post_remove() {
  local dir
  dir=$(_fnox_wraps_file) dir="${dir%/*}"
  [[ -d "$dir" ]] || return 0
  if [[ -d "$dir/daemon" ]]; then
    if command -v fnox >/dev/null 2>&1; then
      FNOX_CONFIG_DIR="$dir" FNOX_DAEMON_SOCKET_DIR="$dir/daemon" fnox daemon stop </dev/null >/dev/null 2>&1 || true
    fi
    rm -f "$dir"/daemon/*fnoxd.sock
    rmdir "$dir/daemon" 2>/dev/null || true
  fi
  rm -f "$dir/wraps" "$dir"/wraps.* "$dir/config.toml" "$dir"/config.toml.*
  # fnox.sh's memo of the organisations' answers (names only)
  if [[ -d "$dir/org" ]]; then
    rm -f "$dir"/org/*
    rmdir "$dir/org" 2>/dev/null || true
  fi
  rmdir "$dir/imports.d" 2>/dev/null || true
  rmdir "$dir" 2>/dev/null || true
}

# ppm calls this after every install/remove run: a full rebuild, which is always right
# Usage: fnox_ppm_changed <package.installed|package.removed> <repo/pkg>...
fnox_ppm_changed() {
  case "${1:-}" in
    package.installed | package.removed) fnox_wraps_build ;;
  esac
}

_fnox_wraps_file() { printf '%s/fnox/wraps\n' "${XDG_STATE_HOME:-$HOME/.local/state}"; }

_fnox_wraps_warn() {
  if declare -F anfs_warn >/dev/null; then anfs_warn "fnox: $*"; else echo "fnox: $*" >&2; fi
}

# Every installed layer's meta.fnox.wrap, as ppm gives it (ppm_installed_meta, lib/ppm/installed.sh,
# in ppm's process: its records are its own), into FNOX_WRAPS_JSON: one JSON object, <org>/<pkg> to
# its value. Each layer is found among its organisation's sources by the resolver ppm has loaded
# (lib/anfs/resolve.sh), so a package installed from two organisations (rjayroach/pi over
# anfs/pi) is read from both, and their declarations add up
FNOX_WRAPS_JSON="{}"
_fnox_wraps_metas() {
  local q v out=""
  FNOX_WRAPS_JSON="{}"
  if ! declare -F anfs_sources >/dev/null || ! declare -F ppm_installed_meta >/dev/null; then
    _fnox_wraps_warn "ppm's library and the anfs resolver are not loaded (run by ppm): the wraps are not rebuilt"
    return 1
  fi
  while IFS=$'\t' read -r q v; do
    [[ -n "$q" && -n "$v" ]] || continue
    out+="${out:+,}\"$q\":$v"
  done < <(ppm_installed_meta fnox.wrap)
  FNOX_WRAPS_JSON="{$out}"
}

# The commands that take only a value declared for them (`meta.fnox.own: [<command>...]`: a
# harness that signs in by subscription, opencode), into FNOX_OWN, " <command> " each: their line
# in the wraps file carries --own (fnox_wrap's), so a shared <VAR> is never fetched for them, only
# <CMD>__<VAR>. A bad entry is a warning naming the package
FNOX_OWN=" "
_fnox_wraps_owns() {
  local q v c
  FNOX_OWN=" "
  declare -F ppm_installed_meta >/dev/null || return 0
  while IFS=$'\t' read -r q v; do
    [[ -n "$q" && -n "$v" ]] || continue
    if [[ "$(yq -p json -r 'tag' <<< "$v" 2>/dev/null)" != "!!seq" ]]; then
      _fnox_wraps_warn "$q: meta.fnox.own is not a list of commands; skipped"
      continue
    fi
    while IFS= read -r c; do
      if [[ ! "$c" =~ ^[A-Za-z0-9_][A-Za-z0-9_-]*$ ]]; then
        _fnox_wraps_warn "$q: meta.fnox.own: '$c' is not a command name (letters, digits, - and _); skipped"
        continue
      fi
      FNOX_OWN+="$c "
    done < <(yq -p json -r '.[] | select(tag == "!!str") // "?"' <<< "$v" 2>/dev/null)
  done < <(ppm_installed_meta fnox.own)
}

# `<org>/<pkg> TAB c:<command> TAB v:<variable>` per declared variable (the prefixes keep an empty
# field a field: tabs run together in read), `v:?` for one that is not a string, and `<org>/<pkg>
# TAB ! TAB !` when its meta.fnox.wrap is not a map
_FNOX_WRAPS_YQ='(to_entries | .[] | select(.value | tag != "!!map") | .key + "\t!\t!"),
  (to_entries | .[] | select(.value | tag == "!!map") | .key as $p | .value | to_entries | .[] |
    (.key | tostring) as $k | .value | ((select(tag == "!!seq") | .[]), select(tag != "!!seq")) |
    (select(tag == "!!str") // "?") as $v | $p + "\tc:" + $k + "\tv:" + $v)'

# Rebuild the wraps file: every installed package's meta.fnox.wrap, merged per command, the
# variables sorted and unique. A bad command or variable is a warning naming the package, and is
# left out. Written whole (a temp file, then mv), so a shell starting meanwhile reads the old one.
fnox_wraps_build() {
  local file out pkg cmd var warned=" "
  file=$(_fnox_wraps_file)
  _fnox_wraps_metas || return 1
  _fnox_wraps_owns
  out=$(yq -p json -N -r "$_FNOX_WRAPS_YQ" <<< "$FNOX_WRAPS_JSON" 2>/dev/null) || out=""
  mkdir -p "${file%/*}" || return 1
  {
    echo "# generated by anfs/fnox from installed packages' meta.fnox.wrap; do not edit"
    while IFS=$'\t' read -r pkg cmd var; do
      [[ -n "$pkg" ]] || continue
      if [[ "$cmd" == "!" ]]; then
        _fnox_wraps_warn "$pkg: meta.fnox.wrap is not a map of commands to variables; skipped"
        continue
      fi
      cmd="${cmd#c:}" var="${var#v:}"
      if [[ ! "$cmd" =~ ^[A-Za-z0-9_][A-Za-z0-9_-]*$ ]]; then
        [[ "$warned" == *" $pkg:$cmd "* ]] ||
          _fnox_wraps_warn "$pkg: meta.fnox.wrap: '$cmd' is not a command name (letters, digits, - and _); skipped"
        warned+="$pkg:$cmd "
        continue
      fi
      if [[ ! "$var" =~ ^[A-Z_][A-Z0-9_]*$ || "$var" == *__* ]]; then
        _fnox_wraps_warn "$pkg: meta.fnox.wrap.$cmd: '$var' is not a variable name ([A-Z_][A-Z0-9_]*, no __); skipped"
        continue
      fi
      printf '%s %s\n' "$cmd" "$var"
      # (--own sorts before every variable: the line is `<command> --own <VAR>...`)
      [[ "$FNOX_OWN" != *" $cmd "* ]] || printf '%s --own\n' "$cmd"
    done <<< "$out" | LC_ALL=C sort -u |
      awk '$1 != c { if (c != "") print line; c = $1; line = $1 } { line = line " " $2 } END { if (c != "") print line }'
  } > "$file.$$" && mv -f "$file.$$" "$file" || { rm -f "$file.$$"; return 1; }
}
