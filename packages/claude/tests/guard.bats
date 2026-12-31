#!/usr/bin/env bats
# lib/agm.d/claude/hook: agm's lifecycle hooks in Claude Code (anfs-1msga): start and before-edit
# (the guard, anfs-1cmao). The hook as Claude Code runs it
# (the event's JSON on stdin), against the core checkout's real agm with a stub wsm naming a space
# whose repository is a real git repo in the test's temp dir; the settings writer putting its
# handlers in beside another owner's, keeping them; and the adapter's guard check. No real claude runs.
# Run: timeout 300 bats packages/claude/tests/guard.bats </dev/null

load helper

setup() {
  claude_setup
  AGM="$CORE/packages/agm/home/.local/bin/agm"
  [[ -x "$AGM" ]] || skip "no agm in the core checkout ($AGM)"
  mkdir -p "$HOME/.local/lib/agm.d" "$HOME/.config/anfs/tools/agm"
  ln -s "$PKG/home/.local/lib/agm.d/claude" "$HOME/.local/lib/agm.d/claude"
  # agm, its library and settings: claude_setup links them (the messages line's agm); again here
  ln -sfn "$AGM" "$HOME/.local/bin/agm"
  mkdir -p "$HOME/.local/lib/anfs/tools"
  ln -sfn "$CORE/packages/agm/home/.local/lib/anfs/tools/agm" "$HOME/.local/lib/anfs/tools/agm"
  ln -sfn "$CORE/packages/agm/home/.config/anfs/tools/agm/agm.env" "$HOME/.config/anfs/tools/agm/agm.env"
  GUARD="$HOME/.local/lib/agm.d/claude/hook"
  export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig" GIT_CONFIG_NOSYSTEM=1
  printf '[user]\n  name = t\n  email = t@t\n[init]\n  defaultBranch = main\n' > "$GIT_CONFIG_GLOBAL"
  SP="$HOME/spaces/acme"
  mkdir -p "$SP/app" "$BATS_TEST_TMPDIR/fx"
  git -C "$SP/app" init -q && git -C "$SP/app" commit -q --allow-empty -m one
  printf 'agm: {hooks: {before-edit: {guard: block}}}\n' > "$SP/space.yml"
  printf '[{"space":"acme","dir":"%s","file":"%s/space.yml"}]\n' "$SP" "$SP" > "$BATS_TEST_TMPDIR/fx/ls.json"
  printf '[{"repository":"acme/app","space":"acme","name":"app","dir":"%s/app"}]\n' "$SP" > "$BATS_TEST_TMPDIR/fx/repos.json"
  # agm reads the spaces from wsm: a stub on PATH, ahead of the real one (~/.local/bin is not on it)
  cat > "$BATS_TEST_TMPDIR/bin/wsm" <<STUB
#!/usr/bin/env bash
case "\$*" in
  # wsm ls --json gives each space's sections (agm reads no space.yml): read from it at the call
  "ls --space all --json"*) s=\$(yq ea -o json -I0 '[select(tag == "!!map")] | (.[] as \$x ireduce ({}; . * \$x)) | with_entries(select(.key == "agm" or .key == "dsm"))' "$SP/space.yml" 2>/dev/null)
                     jq -c --argjson s "\${s:-null}" 'map(. + {sections: (\$s // {})})' "$BATS_TEST_TMPDIR/fx/ls.json" ;;
  "repo ls --space all --json"*) cat "$BATS_TEST_TMPDIR/fx/repos.json" ;;
  # wsm exec (anfs-7lsa5): where it ran, and with what stdin; what it says, the fixture's
  exec) { echo "\$PWD"; [ -t 0 ] && echo terminal || echo none; } > "$BATS_TEST_TMPDIR/fx/enter.ran"
       cat "$BATS_TEST_TMPDIR/fx/enter.txt" 2>/dev/null || true ;;
  *) echo '[]' ;;
esac
STUB
  chmod +x "$BATS_TEST_TMPDIR/bin/wsm"
  ln -s "$AGM" "$BATS_TEST_TMPDIR/bin/agm"
  unset ANFS_ACTOR
}

# The hook's entry <entry> with the event <json> on stdin
hook() { run bash -c '"$1" "$2" <<< "$3"' _ "$GUARD" "$1" "$2"; }
edit() { hook before-edit '{"session_id":"s1","cwd":"'"$SP"'","tool_name":"Edit","tool_input":{"file_path":"'"$1"'"}}'; }

@test "before-edit: a governed repo's default branch is denied, agm's reason with it" {
  edit "$SP/app/README.md"
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<< "$output")" = deny ]
  [ "$(jq -r .hookSpecificOutput.hookEventName <<< "$output")" = PreToolUse ]
  [[ "$(jq -r .hookSpecificOutput.permissionDecisionReason <<< "$output")" == "agm guard: this change is blocked: $SP/app/README.md is on the default branch (main) of acme/app"*"Do not ask for a skip"* ]]
  # a relative path, by the session's cwd
  edit "app/new.rb"
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<< "$output")" = deny ]
  # NotebookEdit's notebook_path
  hook before-edit '{"cwd":"'"$SP"'","tool_input":{"notebook_path":"'"$SP"'/app/n.ipynb"}}'
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<< "$output")" = deny ]
}

@test "before-edit: nothing on a branch, outside every repo, with no agm; warn and a skip are context" {
  git -C "$SP/app" switch -q -c work
  edit "$SP/app/README.md"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  git -C "$SP/app" switch -q main
  edit "$BATS_TEST_TMPDIR/elsewhere.txt"
  [ -z "$output" ]
  printf 'agm: {hooks: {before-edit: {guard: warn}}}\n' > "$SP/space.yml"
  edit "$SP/app/README.md"
  [ "$(jq -r '.hookSpecificOutput | has("permissionDecision")' <<< "$output")" = false ]
  [[ "$(jq -r .hookSpecificOutput.additionalContext <<< "$output")" == "agm guard: warning: "* ]]
  printf 'agm: {hooks: {before-edit: {guard: block}}}\n' > "$SP/space.yml"
  ( cd "$SP" && _ANFS_TEST_TERMINAL=1 "$AGM" skip "a release" </dev/null >/dev/null )
  edit "$SP/app/README.md"
  [[ "$(jq -r .hookSpecificOutput.additionalContext <<< "$output")" == *"the person's exception"* ]]
  # no agm: the hook does nothing (the guard is not this machine's)
  rm "$BATS_TEST_TMPDIR/bin/agm" "$HOME/.local/bin/agm"
  edit "$SP/app/README.md"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "start: ANFS_ACTOR into CLAUDE_ENV_FILE, once; the start hook's text as context" {
  export CLAUDE_ENV_FILE="$BATS_TEST_TMPDIR/env"
  hook start '{"session_id":"abc-1","cwd":"'"$SP"'"}'
  [ "$status" -eq 0 ] && [ -z "$output" ]
  # a start hook: its text is the session's context
  printf 'agm: {hooks: {start: {read: [NOTES.md]}, before-edit: {guard: block}}}\n' > "$SP/space.yml"
  printf 'the notes\n"quoted"\n' > "$SP/NOTES.md"
  hook start '{"session_id":"abc-1","cwd":"'"$SP"'/app"}'
  [ "$(jq -r .hookSpecificOutput.hookEventName <<< "$output")" = SessionStart ]
  [ "$(jq -r .hookSpecificOutput.additionalContext <<< "$output")" = $'the notes\n"quoted"' ]
  hook start '{"session_id":"abc-1","cwd":"'"$SP"'"}'
  [ "$(cat "$CLAUDE_ENV_FILE")" = 'export ANFS_ACTOR=claude:abc-1' ]
  # an agent's skip, in that shell, is refused
  run bash -c 'source "$1"; cd "$2" && _ANFS_TEST_TERMINAL=1 "$3" skip "please" </dev/null' _ "$CLAUDE_ENV_FILE" "$SP" "$AGM"
  [ "$status" -eq 77 ]
}

@test "start: wsm exec in the session's directory with no terminal; what it said first in the context" {
  hook start '{"session_id":"abc-1","cwd":"'"$SP"'"}'
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ "$(cat "$BATS_TEST_TMPDIR/fx/enter.ran")" = "$SP"$'\nnone' ]
  printf 'wsm: acme: linked 1 file\nwsm: acme: not done (on_enter ask, no terminal): clone "app"; wsm install acme does it\n' > "$BATS_TEST_TMPDIR/fx/enter.txt"
  hook start '{"session_id":"abc-1","cwd":"'"$SP"'"}'
  [ "$(jq -r .hookSpecificOutput.additionalContext <<< "$output")" = $'wsm: acme: linked 1 file\nwsm: acme: not done (on_enter ask, no terminal): clone "app"; wsm install acme does it' ] || { echo "$output"; false; }
  # with the start hook's own text: wsm's first, then a blank line
  printf 'agm: {hooks: {start: {read: [NOTES.md]}, before-edit: {guard: block}}}\n' > "$SP/space.yml"
  printf 'the notes\n' > "$SP/NOTES.md"
  hook start '{"session_id":"abc-1","cwd":"'"$SP"'"}'
  [ "$(jq -r .hookSpecificOutput.additionalContext <<< "$output")" = $'wsm: acme: linked 1 file\nwsm: acme: not done (on_enter ask, no terminal): clone "app"; wsm install acme does it\n\nthe notes' ] || { echo "$output"; false; }
}

@test "start: Claude Code's process as --pid, so agm records a session it did not start (agm session ls); stop takes it away" {
  local R="$XDG_STATE_HOME/anfs/tools/agm/sessions"
  # the hook run under a process named claude (a link to bash: its command's name is claude), as Claude Code runs it
  mkdir -p "$BATS_TEST_TMPDIR/cc" && ln -s "$(command -v bash)" "$BATS_TEST_TMPDIR/cc/claude"
  run "$BATS_TEST_TMPDIR/cc/claude" -c 'echo "$$" > "$1/cc/pid"; "$2" start <<< "$3"; [ -f "$4/claude_abc-1" ] && cut -f1,2,5,7 "$4/claude_abc-1"; true' \
    _ "$BATS_TEST_TMPDIR" "$GUARD" '{"session_id":"abc-1","cwd":"'"$SP"'"}' "$R"
  [ "$status" -eq 0 ]
  [ "$output" = "claude:abc-1"$'\t'"$(cat "$BATS_TEST_TMPDIR/cc/pid")"$'\t'"acme"$'\t'"claude" ] || { echo "$output"; ls -la "$R" 2>&1; false; }
  hook stop '{"session_id":"abc-1","cwd":"'"$SP"'","hook_event_name":"SessionEnd"}'
  [ ! -e "$R/claude_abc-1" ]
}

@test "stop: SessionEnd ends the session's notes in every job, wherever it is; a subagent's edits are its own, ended by its SubagentStop" {
  local jobs="$XDG_DATA_HOME/anfs/organizations/acme/jobs" P="$XDG_STATE_HOME/anfs/tools/agm/presence"
  mkdir -p "$jobs/navy/app" "$jobs/dory/app"
  for j in navy dory; do printf 'branch: %s\nnumber: 1\nrepos: []\n' "$j" > "$jobs/$j/.job.yml"; git -C "$jobs/$j/app" init -q; done
  unset ANFS_ACTOR ANFS_AGM_SESSION_NAME CLAUDECODE CLAUDE_CODE_SESSION_ID
  # the session (its directory the space) edits in navy; its subagent in dory (no guard cache: the
  # adapter runs agm for a path in a git work tree; agm's cache here lists no repository)
  local cache="${ANFS_AGM_CACHE_HOME:-$XDG_CACHE_HOME/anfs/tools/agm}/guard.tsv"
  hook before-edit '{"session_id":"abcdef1234567","cwd":"'"$SP"'","tool_name":"Edit","tool_input":{"file_path":"'"$jobs"'/navy/app/x"}}'
  rm -f "$cache"
  hook before-edit '{"session_id":"abcdef1234567","agent_id":"a77f00ba11","cwd":"'"$SP"'","tool_name":"Write","tool_input":{"file_path":"'"$jobs"'/dory/app/y"}}'
  [ -f "$P/navy/claude_abcdef12" ] || { ls -R "$P" 2>&1; false; }
  [ -f "$P/dory/claude_abcdef12_a77f00ba" ]
  [ "$(cut -f1 "$P/dory/claude_abcdef12_a77f00ba")" = "claude:abcdef12/a77f00ba" ]
  # the subagent's end: its notes alone
  hook stop '{"session_id":"abcdef1234567","agent_id":"a77f00ba11","cwd":"'"$SP"'","hook_event_name":"SubagentStop"}'
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$P/dory" ] && [ -f "$P/navy/claude_abcdef12" ]
  # the session's end
  hook stop '{"session_id":"abcdef1234567","cwd":"'"$SP"'","hook_event_name":"SessionEnd","reason":"other"}'
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$P/navy" ]
}

@test "the settings: the guard's handlers beside another owner's; each kept by the other; the adapter's guard check" {
  S="$HOME/.claude/settings.json"
  # someone else's pre-edit handler is there first
  mkdir -p "$HOME/.claude"
  printf '{"hooks":{"PreToolUse":[{"matcher":"Edit|Write","hooks":[{"type":"command","command":"%s/.local/lib/other/hook","args":["pre-edit"]}]}]}}\n' "$HOME" > "$S"
  run "$HOME/.local/lib/agm.d/claude/adapter" guard check
  [ "$status" -eq 1 ]
  [[ "$output" == *"not in ~/.claude/settings.json (agm apply)"* ]]
  "$SET" install >/dev/null
  pre() { jq -r '[.hooks.PreToolUse[] | .hooks[] | (.command | sub(".*/\\.local/lib/"; "")) + " " + ((.args // []) | join(" "))] | join(",")' "$S"; }
  [ "$(pre)" = "other/hook pre-edit,agm.d/claude/hook before-edit" ]
  run "$HOME/.local/lib/agm.d/claude/adapter" guard check
  [ "$status" -eq 0 ] && [[ "$output" == "the guard's before-edit hook is in ~/.claude/settings.json" ]]
  # ours out: the other's stay
  "$SET" remove >/dev/null
  [ "$(pre)" = "other/hook pre-edit" ]
}
