#!/usr/bin/env bats
# lib/wsm.d/claude/settings (agents/06b2 and the status line; moved here from anfs/wsm's
# claude-settings.bats by agents/06's to-stack). The coordinator's hooks go into the person's
# ~/.claude/settings.json (the test's HOME), written by this package's install.sh (post_install:
# settings install) and taken out by its removal: the package owns only the handlers whose command
# is its adapter (~/.local/lib/wsm.d/claude/hook) and merges them in, keeping everything else;
# idempotent; not JSON or a link refused; settings status warns when they are wrong. Its
# statusLine is always written where the slot is free or ours, never over the person's own: there
# is no switch here (agents/06's anfs-key: a space's anfs:, read by the hook). jq only checks the
# JSON here.
# Run: bats packages/claude/tests/settings.bats

load helper

setup() {
  claude_setup
  H="$HOOK"
  G="$HOME/.local/lib/agm.d/claude/hook"
  S="$HOME/.claude/settings.json"
  export H G
}

settings() { "$SET" "$@"; }

# the hook handlers of <event>, one line each: their args joined, then the flags
handlers() {
  jq -r --arg e "$1" '.hooks[$e] // [] | .[] | .hooks[] |
    [(.command | if . == env.H then "H" elif . == env.G then "G" else . end), ((.args // []) | join(" ")),
     (if .asyncRewake then "rewake" else "sync" end), (.timeout | tostring)] | join("|")' "${2:-$S}"
}

# --- ~/.claude/settings.json -------------------------------------------------------------------

@test "install and remove in a job's sandbox (the user's own HOME) are refused, the file untouched; a test's HOME is no sandbox's (anfs-dvzsb)" {
  mkdir -p "$HOME/.claude"; echo '{"mine":1}' > "$S"
  ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$HOME" run settings install
  [ "$status" -eq 1 ] && [[ "$output" == *"claude-anfs install left alone"* ]] || { echo "$output"; false; }
  ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$HOME" run settings remove
  [ "$status" -eq 1 ] && [[ "$output" == *"claude-anfs remove left alone"* ]]
  [ "$(cat "$S")" = '{"mine":1}' ]
  ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$BATS_TEST_TMPDIR/elsewhere" run settings install
  [ "$status" -eq 0 ] && [ "$(jq -r .mine "$S")" = 1 ] && [ "$(handlers PreToolUse)" = "G|before-edit|sync|5" ]
}

@test "install: the five entries, the absolute path, exec form, asyncRewake with a day's timeout" {
  run settings install
  [ "$status" -eq 0 ]
  [[ "$output" == "claude settings: written (~/.claude/settings.json: the coordinator's hooks, agm's hooks and the status line)" ]] || { echo "$output"; false; }
  [[ "$H" == /* && "$H" == "$HOME/.local/lib/wsm.d/claude/hook" ]]
  [ "$(handlers SessionStart)" = $'H|session-start|sync|10\nH|listen --max 86340|rewake|86400\nG|start|sync|15' ]
  [ "$(handlers PreToolUse)" = "G|before-edit|sync|5" ]
  [ "$(jq -r '.hooks.PreToolUse[0].matcher' "$S")" = "Edit|Write|MultiEdit|NotebookEdit" ]
  run settings guard
  [ "$status" -eq 0 ] && [[ "$output" == "the guard's before-edit hook is in ~/.claude/settings.json" ]]
  [ "$(handlers Stop)" = "H|listen --max 86340|rewake|86400" ]
  [ "$(handlers UserPromptSubmit)" = "H|prompt|sync|5" ]
  [ "$(handlers SessionEnd)" = $'H|session-end|sync|3\nG|stop|sync|5' ]
  [ "$(handlers SubagentStop)" = "G|stop|sync|5" ]
  # exec form: command and args, every one a command hook
  [ "$(jq '[.hooks[][] | .hooks[] | select(.type != "command" or (.args | type) != "array")] | length' "$S")" -eq 0 ]
  # idempotent: the same bytes, nothing written
  local sum
  sum=$(cksum < "$S")
  run settings install
  [[ "$output" == "claude settings: up to date"* ]]
  [ "$(cksum < "$S")" = "$sum" ]
  run settings status
  [ "$status" -eq 0 ] && [ "$output" = "claude settings: ok (~/.claude/settings.json, ~/.claude.json)" ]
}

# Every command settings.json keeps (the hooks' and the statusLine's), one per line, and whether it
# is there: "<path> yes|no"
commands() {
  jq -r '[.hooks[][].hooks[].command] + [.statusLine.command | capture("^.(?<p>[^\u0027]*)\u0027 statusline$").p] | unique | .[]' "$S" |
    while IFS= read -r c; do if [[ -x "$c" ]]; then echo "$c yes"; else echo "$c no"; fi; done
}

@test "the hooks and the statusLine name where the adapters are: the home's, else the package root's (anfs-20z3d)" {
  # the home layout (no ANFS_PACKAGE_ROOT): both adapters linked into ~/.local/lib, as ppm links them
  mkdir -p "$HOME/.local/lib/agm.d"
  ln -s "$PKG/home/.local/lib/agm.d/claude" "$HOME/.local/lib/agm.d/claude"
  run env -u ANFS_PACKAGE_ROOT "$SET" install
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(commands)" = "$HOME/.local/lib/agm.d/claude/hook yes"$'\n'"$HOME/.local/lib/wsm.d/claude/hook yes" ] || { commands; false; }
  # a package root (Cherry's: install.sh --dev): the package's files under it, nothing of it in
  # ~/.local/lib but anfs/; the writer run from the root's copy
  rm "$HOME/.local/lib/agm.d/claude" "$HOME/.local/lib/wsm.d/claude"
  local root="$HOME/.local/share/anfs/extensions"
  mkdir -p "$root/.local/lib/wsm.d" "$root/.local/lib/agm.d"
  ln -s "$PKG/home/.local/lib/wsm.d/claude" "$root/.local/lib/wsm.d/claude"
  ln -s "$PKG/home/.local/lib/agm.d/claude" "$root/.local/lib/agm.d/claude"
  run env ANFS_PACKAGE_ROOT="$root" "$root/.local/lib/wsm.d/claude/settings" install
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(commands)" = "$root/.local/lib/agm.d/claude/hook yes"$'\n'"$root/.local/lib/wsm.d/claude/hook yes" ] || { commands; false; }
  [ "$(jq -r .statusLine.command "$S")" = "'$root/.local/lib/wsm.d/claude/hook' statusline" ]
  run env ANFS_PACKAGE_ROOT="$root" "$root/.local/lib/wsm.d/claude/settings" status
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  # install.sh's callback for wsm: the root's writer too
  ANFS_PACKAGE_ROOT="$root" run bash -c 'source "$ANFS_LIB/bash.sh"; source "$ANFS_LIB/paths.sh"; source "$ANFS_LIB/log.sh"; source "$ANFS_LIB/callbacks.sh"
    ppm_fail() { echo "FAIL $*"; }; _PPM_CURRENT_PACKAGE=anfs/claude; source "$1/install.sh"; post_install' _ "$PKG"
  [ "$status" -eq 0 ] && [[ "$output" != *FAIL* ]] || { echo "$output"; false; }
  [ "$(commands)" = "$root/.local/lib/agm.d/claude/hook yes"$'\n'"$root/.local/lib/wsm.d/claude/hook yes" ] || { commands; false; }
  grep -qF "$root/.local/lib/wsm.d/claude/settings __callback" "$ANFS_STATE_HOME/callbacks/wsm.yml" || { cat "$ANFS_STATE_HOME/callbacks/wsm.yml"; false; }
}

@test "a person's settings are kept: keys, their own hooks, their handlers first in our events; remove takes only ours" {
  mkdir -p "$HOME/.claude"
  cat > "$S" <<'EOF'
{
  "permissions": {"allow": ["Bash(ls:*)"], "deny": []},
  "env": {"FOO": "bar"},
  "hooks": {
    "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "/usr/local/bin/guard", "args": ["x"]}]}],
    "Stop": [{"hooks": [{"type": "command", "command": "/opt/herdr/hook", "timeout": 7}]}]
  },
  "model": "opus"
}
EOF
  printf '{"permissions":{"allow":["Bash(rm:*)"]}}\n' > "$HOME/.claude/settings.local.json"
  local before_local
  before_local=$(cat "$HOME/.claude/settings.local.json")
  settings install >/dev/null
  [ "$(jq -c .permissions "$S")" = '{"allow":["Bash(ls:*)"],"deny":[]}' ]
  [ "$(jq -r .env.FOO "$S")" = bar ] && [ "$(jq -r .model "$S")" = opus ]
  [ "$(handlers PreToolUse)" = $'/usr/local/bin/guard|x|sync|null\nG|before-edit|sync|5' ]
  [ "$(handlers Stop)" = $'/opt/herdr/hook||sync|7\nH|listen --max 86340|rewake|86400' ]
  [ "$(cat "$HOME/.claude/settings.local.json")" = "$before_local" ]
  # an older entry of ours (another path to the hook) is outdated, then replaced
  jq '.hooks.Stop += [{"hooks":[{"type":"command","command":"/old/home/.local/lib/wsm.d/claude/hook","args":["listen"]}]}]' "$S" > "$S.n" && mv "$S.n" "$S"
  run settings status
  [ "$status" -eq 1 ]
  [[ "$output" == *"~/.claude/settings.json: anfs/claude's Claude Code hooks are outdated: ppm install anfs/claude writes them"* ]] || { echo "$output"; false; }
  settings install >/dev/null
  [ "$(handlers Stop)" = $'/opt/herdr/hook||sync|7\nH|listen --max 86340|rewake|86400' ]
  # remove: our hooks out, the person's file stays
  run settings remove
  [ "$status" -eq 0 ] && [[ "$output" == *"taken out of ~/.claude/settings.json"* ]]
  [ "$(jq -r '.hooks | keys | join(",")' "$S")" = PreToolUse,Stop ]
  [ "$(handlers Stop)" = "/opt/herdr/hook||sync|7" ]
  [ "$(jq -r .model "$S")" = opus ]
  [ "$(cat "$HOME/.claude/settings.local.json")" = "$before_local" ]
  # without our hooks: nothing to warn about, nothing to remove
  run settings status
  [ "$status" -eq 0 ] && [ "$output" = "claude settings: missing (~/.claude/settings.json, ~/.claude.json)" ]
  local sum
  sum=$(cksum < "$S")
  run settings remove
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ "$(cksum < "$S")" = "$sum" ]
}

@test "ours are only the adapter's at lib/wsm.d/claude/: an entry or statusLine at another path is not touched" {
  mkdir -p "$HOME/.claude"
  # what the adapter wrote at its old path, ~/.local/lib/anfs.d/claude/hook (taken out by hand)
  cat > "$S" <<'EOF'
{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "/x/.local/lib/anfs.d/claude/hook", "args": ["listen"]}]}]},
 "statusLine": {"type": "command", "command": "'/x/.local/lib/anfs.d/claude/hook' statusline"}}
EOF
  run settings install
  [ "$status" -eq 0 ]
  [[ "$output" == *"statusLine is yours ('/x/.local/lib/anfs.d/claude/hook' statusline): kept"* ]] || { echo "$output"; false; }
  [ "$(handlers Stop)" = $'/x/.local/lib/anfs.d/claude/hook|listen|sync|null\nH|listen --max 86340|rewake|86400' ]
  settings remove >/dev/null
  [ "$(handlers Stop)" = "/x/.local/lib/anfs.d/claude/hook|listen|sync|null" ]
  [ "$(jq -r .statusLine.command "$S")" = "'/x/.local/lib/anfs.d/claude/hook' statusline" ]
}

@test "remove: a file with only our hooks goes; ~/.claude stays" {
  settings install >/dev/null
  settings remove >/dev/null
  [ ! -e "$S" ] && [ -d "$HOME/.claude" ]
}

@test "not a JSON object, or a link, is refused, saying so; status warns" {
  mkdir -p "$HOME/.claude"
  printf '{ "permissions": oops\n' > "$S"
  run settings install
  [ "$status" -ne 0 ]
  [[ "$output" == *"settings.json is not a JSON object"* ]]
  [ "$(cat "$S")" = '{ "permissions": oops' ]
  run settings status
  [ "$status" -eq 1 ] && [[ "$output" == *"is not a JSON object"* ]]
  run settings remove
  [ "$status" -eq 0 ] && [ "$(cat "$S")" = '{ "permissions": oops' ]
  printf '[1]\n' > "$S"
  run settings install
  [ "$status" -ne 0 ]
  printf '{}\n' > "$BATS_TEST_TMPDIR/real.json"
  rm "$S" && ln -s "$BATS_TEST_TMPDIR/real.json" "$S"
  run settings install
  [ "$status" -ne 0 ]
  [[ "$output" == *"settings.json is a link"*"one owner"* ]] || { echo "$output"; false; }
  [ "$(cat "$BATS_TEST_TMPDIR/real.json")" = '{}' ]
  run settings status
  [ "$status" -eq 1 ] && [[ "$output" == *"is a link"* ]]
}

@test "anfs/claude's install.sh: post_install writes the hooks, post_remove takes them out" {
  run bash -c 'ppm_fail() { echo "FAIL $*"; return 1; }; user_message() { :; }
    source "$1/install.sh"; post_install' _ "$PKG"
  [ "$status" -eq 0 ] && [[ "$output" != *FAIL* ]] || { echo "$output"; false; }
  [ "$(handlers Stop)" = "H|listen --max 86340|rewake|86400" ]
  run bash -c 'user_message() { :; }; source "$1/install.sh"; post_remove' _ "$PKG"
  [ "$status" -eq 0 ]
  [ ! -e "$S" ]
  # a refused file: post_install says so through ppm_fail, and goes on
  mkdir -p "$HOME/.claude"
  printf '[1]\n' > "$S"
  run bash -c 'ppm_fail() { echo "FAIL $*"; return 1; }; user_message() { :; }
    source "$1/install.sh"; post_install' _ "$PKG"
  [ "$status" -eq 0 ] && [[ "$output" == *"FAIL anfs/claude could not write its Claude Code hooks (above): fix that, then ppm install anfs/claude"* ]] || { echo "$output"; false; }
}

# --- the status line ------------------------------------------------------------------------------

sl() { jq -c '.statusLine // empty' "$S"; }

@test "the status line: always written, quoted for a shell; remove takes it out" {
  settings install >/dev/null
  [ "$(sl)" = "{\"type\":\"command\",\"command\":\"'$H' statusline\"}" ] || { sl; false; }
  # the command runs in a shell: outside a space it prints nothing and exits 0
  run sh -c "$(jq -r .statusLine.command "$S")" < <(printf '{"session_id":"s1","cwd":"%s"}' "$HOME")
  [ "$status" -eq 0 ] && [ -z "$output" ]
  run settings install
  [[ "$output" == "claude settings: up to date"* ]]
  # moved inside the file by someone else: still ours, still up to date
  jq '{statusLine} + del(.statusLine)' "$S" > "$S.n" && mv "$S.n" "$S"
  run settings install
  [[ "$output" == "claude settings: up to date"* ]] || { echo "$output"; false; }
  # taken out by hand: status says outdated, install writes it back
  jq 'del(.statusLine)' "$S" > "$S.n" && mv "$S.n" "$S"
  run settings status
  [ "$status" -eq 1 ] && [[ "$output" == *"outdated: ppm install anfs/claude writes them"* ]]
  settings install >/dev/null
  [ -n "$(sl)" ]
  run settings remove
  [ "$status" -eq 0 ] && [ ! -e "$S" ]
}

@test "a person's statusLine is never touched: install says how to compose; remove leaves it" {
  mkdir -p "$HOME/.claude"
  printf '{"statusLine":{"type":"command","command":"~/.claude/sl.sh","padding":1},"model":"opus"}\n' > "$S"
  local mine='{"type":"command","command":"~/.claude/sl.sh","padding":1}'
  run settings install
  [ "$status" -eq 0 ]
  [[ "$output" == *"claude settings: statusLine is yours (~/.claude/sl.sh): kept; for the coordinator's line, have it also run '$H' statusline with the same stdin and print what that prints"* ]] || { echo "$output"; false; }
  [[ "$output" == *"written (~/.claude/settings.json: the coordinator's hooks, agm's hooks)" ]]
  [ "$(sl)" = "$mine" ]
  settings remove >/dev/null
  [ "$(jq -c . "$S")" = '{"statusLine":'"$mine"',"model":"opus"}' ]
}

@test "no switch: no settings config, no claude-anfs settings file, the environment's old name ignored; no plugin directories" {
  run settings config list
  [ "$status" -eq 64 ]
  [ ! -e "$PKG/home/.config/claude-anfs" ]
  run env CLAUDE_ANFS_STATUSLINE=off "$SET" install
  [ "$status" -eq 0 ] && [ -n "$(sl)" ]
  # the plugin search paths and the marketplaces' clones are gone (agents/06's anfs-key)
  [ ! -e "$PKG/home/.config/claude" ]
  not grep -qE 'plugins\.d|plugin-dir|marketplace' "$PKG/install.sh" "$PKG/home/.config/sh/20-tools/claude.sh" "$PKG/README.md"
  not grep -qE 'x_install|REPOS|PLUGINS_DIR' "$PKG/install.sh"
  run bash -c 'user_message() { :; }; source "$1/install.sh"; declare -F x_install' _ "$PKG"
  [ "$status" -ne 0 ]
}

@test "settings: an unknown command is a usage error; help names install, remove and status" {
  run settings bogus
  [ "$status" -eq 64 ]
  run settings help
  [ "$status" -eq 0 ]
  [[ "$output" == *"install"* && "$output" == *"remove"* && "$output" == *"status"* ]]
  [ ! -e "$S" ]
}
