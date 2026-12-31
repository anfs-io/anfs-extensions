#!/usr/bin/env bats
# lib/wsm.d/claude/settings beyond its hooks (anfs-foxoq): Remote Control at every session's start
# (remoteControlAtStartup in ~/.claude/settings.json) while agm's ANFS_AGM_REMOTE is on, and anfs's
# folders trusted in ~/.claude.json (projects["<dir>"].hasTrustDialogAccepted, the docs' way to
# trust a folder by hand): every organisation's directory, its jobs' root and every space's
# directory, keyed as Claude Code keys trust (a git repository's root, a worktree's main
# checkout's). What install changed is recorded, so remove, a space gone and the setting turned
# off undo only that, and only where it is still what was written; the person's own keys stay.
# All in the test's HOME: no real claude runs.
# Run: bats packages/claude/tests/trust.bats

load helper

setup() {
  claude_setup
  S="$HOME/.claude/settings.json"
  J="$HOME/.claude.json"
  REC="$XDG_STATE_HOME/anfs/tools/claude-anfs/changes.json"
}

settings() { "$SET" "$@"; }
agm() { "$HOME/.local/bin/agm" "$@"; }
remote() { agm config set "ANFS_AGM_REMOTE=$1" >/dev/null; }
rc() { jq -c 'if has("remoteControlAtStartup") then .remoteControlAtStartup else "unset" end' "$S"; }
trusted() { jq -r '.projects // {} | to_entries[] | select(.value.hasTrustDialogAccepted == true) | .key' "$J" | sort; }

# an organisation acme with a root space and a space acme/web, installed
spaces() {
  mksource acme >/dev/null
  space_def acme <<<'agm: {coordinator: none}'
  space_def acme web <<<'agm: {coordinator: none}'
  wsm install acme >/dev/null 2>&1
  wsm install acme/web >/dev/null 2>&1
  [ -d "$ORGS/acme/spaces/web" ]
}

@test "Remote Control: off by default, nothing written; on: true at install; off again: set back" {
  run settings install
  [ "$status" -eq 0 ] && [ "$(rc)" = '"unset"' ]
  remote on
  run settings status
  [ "$status" -eq 1 ] && [[ "$output" == "claude settings: outdated"* ]] || { echo "$output"; false; }
  run settings install
  [ "$status" -eq 0 ] && [[ "$output" == *"Remote Control at every session's start"* ]] || { echo "$output"; false; }
  [ "$(rc)" = true ]
  run settings status
  [ "$status" -eq 0 ] && [[ "$output" == "claude settings: ok"* ]]
  remote off
  settings install >/dev/null
  [ "$(rc)" = '"unset"' ] && [ ! -e "$REC" ]
}

@test "Remote Control: the person's own value is what remove and off put back; their own true is never taken" {
  mkdir -p "$HOME/.claude"; echo '{"remoteControlAtStartup":false,"model":"opus"}' > "$S"
  remote on
  settings install >/dev/null
  [ "$(rc)" = true ] && [ "$(jq -c .remote "$REC")" = '{"had":true,"value":false}' ]
  settings remove >/dev/null
  [ "$(jq -c . "$S")" = '{"remoteControlAtStartup":false,"model":"opus"}' ]
  # their own true (/config): not ours, kept by off and by remove
  echo '{"remoteControlAtStartup":true}' > "$S"
  remote off
  settings install >/dev/null
  [ "$(rc)" = true ]
  settings remove >/dev/null
  [ "$(rc)" = true ]
  # turned off by them after we turned it on: off and remove leave their false
  echo '{}' > "$S"; remote on; settings install >/dev/null; [ "$(rc)" = true ]
  jq '.remoteControlAtStartup = false' "$S" > "$S.n" && mv "$S.n" "$S"
  remote off; settings install >/dev/null
  [ "$(rc)" = false ]
}

@test "trust: every organisation's directory, its jobs' root and every space's; the person's keys and projects kept" {
  spaces
  printf '{"numStartups":3,"projects":{"/elsewhere":{"hasTrustDialogAccepted":true,"allowedTools":[]}}}\n' > "$J"
  run settings install
  [ "$status" -eq 0 ] && [[ "$output" == *"~/.claude.json: 4 of anfs's folders trusted"* ]] || { echo "$output"; false; }
  [ "$(trusted)" = "$(printf '%s\n' /elsewhere "$ORGS/acme" "$ORGS/acme/jobs" "$ORGS/acme/spaces" "$ORGS/acme/spaces/web" | sort)" ] || { trusted; false; }
  [ "$(jq -r .numStartups "$J")" = 3 ] && [ "$(stat -f %Lp "$J" 2>/dev/null || stat -c %a "$J")" = 600 ]
  run settings status
  [ "$status" -eq 0 ] && [[ "$output" == "claude settings: ok (~/.claude/settings.json, ~/.claude.json)" ]]
  run settings install
  [[ "$output" != *"trusted"* ]] || { echo "$output"; false; }
  settings remove >/dev/null
  [ "$(jq -c . "$J")" = '{"numStartups":3,"projects":{"/elsewhere":{"hasTrustDialogAccepted":true,"allowedTools":[]}}}' ]
  [ ! -e "$REC" ]
}

@test "trust: a folder trusted already is not ours; one whose entry Claude Code made keeps its other keys on remove" {
  spaces
  jq -n --arg a "$ORGS/acme" --arg w "$ORGS/acme/spaces/web" \
    '{projects: {($a): {hasTrustDialogAccepted: true}, ($w): {hasTrustDialogAccepted: false, lastCost: 1}}}' > "$J"
  settings install >/dev/null
  [ "$(jq -r --arg w "$ORGS/acme/spaces/web" '.projects[$w].hasTrustDialogAccepted' "$J")" = true ]
  [ "$(jq -r 'keys | join(" ")' <<< "$(jq '.trust' "$REC")")" = "$ORGS/acme/jobs $ORGS/acme/spaces $ORGS/acme/spaces/web" ]
  settings remove >/dev/null
  [ "$(jq -c --arg a "$ORGS/acme" '.projects[$a]' "$J")" = '{"hasTrustDialogAccepted":true}' ]
  [ "$(jq -c --arg w "$ORGS/acme/spaces/web" '.projects[$w]' "$J")" = '{"hasTrustDialogAccepted":false,"lastCost":1}' ]
  [ "$(jq -r '.projects | length' "$J")" = 2 ]
}

@test "trust: no ~/.claude.json yet is made with the trust alone, and goes on remove; a space removed gives its folder back" {
  spaces
  settings install >/dev/null
  [ -f "$J" ] && [ "$(jq -r 'keys | join(" ")' "$J")" = projects ]
  wsm remove acme/web -y >/dev/null 2>&1 || wsm remove acme/web >/dev/null 2>&1
  [ ! -e "$ORGS/acme/spaces/web/space.yml" ] || [ "$(ANFS_SCOPE=all wsm ls --json | jq '[.[] | select(.space == "acme/web" and .dir != null)] | length')" = 0 ] || skip "wsm remove left acme/web installed"
  run settings status
  [ "$status" -eq 1 ] && [[ "$output" == *"trusted for spaces gone"* ]] || { echo "$output"; false; }
  run settings install
  [[ "$output" == *"0 of anfs's folders trusted, 1 given back"* ]] || { echo "$output"; false; }
  [ "$(jq -r --arg w "$ORGS/acme/spaces/web" '.projects | has($w)' "$J")" = false ]
  settings remove >/dev/null
  [ ! -e "$J" ]
}

@test "trust: a space in a git repository is keyed on the repository's root, a worktree's on its main checkout's" {
  command -v git >/dev/null || skip "no git"
  spaces
  git -C "$ORGS/acme/spaces/web" init -q
  git -C "$ORGS/acme/spaces/web" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  mkdir -p "$ORGS/acme/spaces/web/sub"
  git -C "$ORGS/acme/spaces/web" worktree add -q "$BATS_TEST_TMPDIR/wt" 2>/dev/null
  # the writer's own key function, on the subfolder and the worktree
  run bash -c 'eval "$(sed -n "/^_trust_key()/,/^}/p" "$1")"; _trust_key "$2"; echo "$REPLY"; _trust_key "$3"; echo "$REPLY"' _ "$SET" "$ORGS/acme/spaces/web/sub" "$BATS_TEST_TMPDIR/wt"
  [ "${lines[0]}" = "$ORGS/acme/spaces/web" ] && [ "${lines[1]}" = "$ORGS/acme/spaces/web" ] || { echo "$output"; false; }
}

@test "not a JSON object, or a link: ~/.claude.json refused, saying so; the hooks still written" {
  spaces
  echo 'nope' > "$J"
  run settings install
  [ "$status" -eq 1 ] && [[ "$output" == *"~/.claude.json is not a JSON object"* ]] || { echo "$output"; false; }
  [ "$(cat "$J")" = nope ] && [ -f "$S" ]
  run settings status
  [ "$status" -eq 1 ] && [[ "$output" == "claude settings: invalid"* ]]
  rm "$J"; echo '{}' > "$BATS_TEST_TMPDIR/j"; ln -s "$BATS_TEST_TMPDIR/j" "$J"
  run settings install
  [ "$status" -eq 1 ] && [[ "$output" == *"~/.claude.json is a link"* ]]
  [ "$(cat "$BATS_TEST_TMPDIR/j")" = '{}' ]
}

@test "__plan: what install would change, a line each, changing nothing" {
  spaces
  remote on
  run settings __plan
  [ "$status" -eq 0 ]
  [[ "$output" == *"Claude Code: anfs's and agm's hooks and the status line into ~/.claude/settings.json"* ]] || { echo "$output"; false; }
  [[ "$output" == *"Claude Code: Remote Control at every session's start"* ]]
  [[ "$output" == *"Claude Code: trust ~/.local/share/anfs/organizations/acme/spaces/web (~/.claude.json; ppm remove anfs/claude gives it back)"* ]]
  [ "$(grep -c '^Claude Code: trust ' <<< "$output")" = 4 ]
  [ ! -e "$S" ] && [ ! -e "$J" ] && [ ! -e "$REC" ]
  settings install >/dev/null
  run settings __plan
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "install.sh: post_install registers wsm's callbacks for the spaces, and the callback trusts a new space; post_remove unregisters" {
  spaces
  run bash -c 'source "$ANFS_LIB/bash.sh"; source "$ANFS_LIB/paths.sh"; source "$ANFS_LIB/log.sh"; source "$ANFS_LIB/callbacks.sh"
    ppm_fail() { echo "FAIL $*"; }; _PPM_CURRENT_PACKAGE=anfs/claude; source "$1/install.sh"; post_install' _ "$PKG"
  [ "$status" -eq 0 ] && [[ "$output" != *FAIL* ]] || { echo "$output"; false; }
  grep -q "wsm.d/claude/settings __callback" "$ANFS_STATE_HOME/callbacks/wsm.yml"
  space_def acme api <<<'agm: {coordinator: none}'
  wsm install acme/api >/dev/null 2>&1
  [ "$(jq -r --arg w "$ORGS/acme/spaces/api" '.projects[$w].hasTrustDialogAccepted' "$J")" = true ] || { cat "$J"; false; }
  run bash -c 'source "$ANFS_LIB/bash.sh"; source "$ANFS_LIB/paths.sh"; source "$ANFS_LIB/log.sh"; source "$ANFS_LIB/callbacks.sh"
    _PPM_CURRENT_PACKAGE=anfs/claude; source "$1/install.sh"; post_remove' _ "$PKG"
  [ "$status" -eq 0 ]
  not grep -q "claude" "$ANFS_STATE_HOME/callbacks/wsm.yml"
  [ ! -e "$J" ] && [ ! -e "$S" ]
}
