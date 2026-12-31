#!/usr/bin/env bats
# lib/agm.d/claude/adapter: agm's harness contract (agm help harnesses) for Claude Code: mcp,
# hooks, guard. A stub claude on PATH records any call; no real claude runs, nothing is spent.
# The HOME and the space are the test's (claude_setup).
# Run: timeout 300 bats packages/claude/tests/agm.bats </dev/null

load helper

setup() {
  claude_setup
  mkdir -p "$HOME/.local/lib/agm.d"
  ln -s "$PKG/home/.local/lib/agm.d/claude" "$HOME/.local/lib/agm.d/claude"
  A="$HOME/.local/lib/agm.d/claude/adapter"
  SPACE="$HOME/spaces/acme"
  mkdir -p "$SPACE"
  export STUBLOG="$BATS_TEST_TMPDIR/claude"
  mkdir -p "$STUBLOG"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "$STUBLOG/args"\n' > "$BATS_TEST_TMPDIR/bin/claude"
  chmod +x "$BATS_TEST_TMPDIR/bin/claude"
}

@test "mcp list: the servers in a space's .mcp.json" {
  run "$A" mcp list "$SPACE"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  printf '{"mcpServers":{"grafana":{},"mine":{}}}\n' > "$SPACE/.mcp.json"
  run "$A" mcp list "$SPACE"
  [ "$output" = $'grafana\nmine' ]
}

@test "hooks: check says missing (1) until sync writes them, then ok (0)" {
  run "$A" hooks check
  [ "$status" -eq 1 ]
  [[ "$output" == *missing* ]]
  run "$A" hooks sync
  [ "$status" -eq 0 ]
  run "$A" hooks check
  [ "$status" -eq 0 ]
  [[ "$output" == *ok* ]]
}

@test "hooks sync in a job's sandbox (the user's own HOME): refused, ~/.claude/settings.json not written; check still reads (anfs-dvzsb)" {
  ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$HOME" run "$A" hooks sync
  [ "$status" -eq 1 ]
  [[ "$output" == *"claude-anfs install left alone: this shell is in job sandbox-guard's sandbox"* ]] || { echo "$output"; false; }
  [ ! -e "$HOME/.claude/settings.json" ]
  ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$HOME" run "$A" hooks check
  [ "$status" -eq 1 ] && [[ "$output" == *missing* ]]
}

@test "a command it does not have: 69; the retired ones too (interactive, turn, attach, statusline)" {
  local c
  for c in frobnicate interactive turn attach statusline; do
    run "$A" "$c"
    [ "$status" -eq 69 ] || { echo "$c: $status"; false; }
  done
  [ ! -e "$STUBLOG/args" ]
}

@test "meta.harness.start: Remote Control named {name}, the local title the same; continue" {
  run yq -o json -I0 '.meta.harness.start' "$PKG/package.yml"
  [ "$status" -eq 0 ]
  [ "$output" = '{"remote_control":["--remote-control","{name}","-n","{name}"],"continue":["--continue"]}' ]
  [ "$(yq -r '.meta.harness.command' "$PKG/package.yml")" = claude ]
  # the ui's words for it: a title and a help, the subscription sign-in and the first run's questions said
  [ "$(yq -r '.meta.harness.remote_control.title' "$PKG/package.yml")" = "Remote Control (use it from your phone or claude.ai)" ]
  [[ "$(yq -r '.meta.harness.remote_control.help' "$PKG/package.yml")" == "Needs a Claude subscription sign-in."*"message box." ]]
}

@test "auth check: claude auth status's loggedIn alone: signed in 0, signed out 1, nothing said 69; never its email" {
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "$STUBLOG/args"\ncat "$STUBLOG/status"\n' > "$BATS_TEST_TMPDIR/bin/claude"
  printf '{"loggedIn":true,"authMethod":"claude.ai","email":"someone@example.com","orgName":"Acme"}\n' > "$STUBLOG/status"
  run "$A" auth check
  [ "$status" -eq 0 ] && [ "$output" = "Claude Code is signed in" ]
  [ "$(cat "$STUBLOG/args")" = $'auth\nstatus\n--json' ]
  printf '{"loggedIn":false,"email":"someone@example.com"}\n' > "$STUBLOG/status"
  run "$A" auth check
  [ "$status" -eq 1 ] && [ "$output" = "Claude Code is not signed in to a Claude account" ]
  printf 'not json\n' > "$STUBLOG/status"
  run "$A" auth check
  [ "$status" -eq 69 ]
  [[ "$output" != *example.com* && "$output" != *Acme* ]]
  run "$A" auth frob
  [ "$status" -eq 64 ]
}

@test "meta.harness.login: its sign-in's words, after its command" {
  [ "$(yq -o json -I0 '.meta.harness.login' "$PKG/package.yml")" = '["auth","login"]' ]
}
