#!/usr/bin/env bats
# The coordinator's hooks fail open (anfs-k61py, task 0): lib/wsm.d/claude/hook and
# lib/agm.d/claude/hook exit 0 with no decision on any internal error (a missing tool, a library
# that does not load, a crash, output that is not the runner's); agm's hook denies only on the
# runner's deliberate decision (deny, its exit 1, its whole object); agm and wsm off PATH are found
# where their packages are placed, the package root's bin too. Stubs stand in for agm and for
# core's libraries; the HOME and every XDG_* directory are the test's (claude_setup).
# Run: timeout 120 bats packages/claude/tests/failsafe.bats </dev/null

load helper
bats_require_minimum_version 1.5.0

setup() {
  claude_setup
  mkdir -p "$HOME/.local/lib/agm.d" "$ORGS/acme/spaces"
  ln -s "$PKG/home/.local/lib/agm.d/claude" "$HOME/.local/lib/agm.d/claude"
  AHOOK="$HOME/.local/lib/agm.d/claude/hook"
  # a git work tree, so before-edit asks agm; no guard cache: agm may guard it
  git init -q -b main "$HOME/repo"
  export ANFS_AGM_CACHE_HOME="$BATS_TEST_TMPDIR/agmcache"
}

edit_input() {
  printf '{"session_id":"abc","cwd":"%s","hook_event_name":"PreToolUse","tool_name":"Edit","tool_input":{"file_path":"%s"}}' "$HOME" "$1"
}
prompt_input() {
  printf '{"session_id":"abcd-1","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"hi"}' "$ORGS/acme/spaces"
}

# stub_agm <exit> <stdout>: agm on PATH prints <stdout> and exits <exit>
stub_agm() {
  printf '#!/usr/bin/env bash\nprintf "%%s" %q\nexit %s\n' "$2" "$1" > "$BATS_TEST_TMPDIR/bin/agm"
  chmod +x "$BATS_TEST_TMPDIR/bin/agm"
}

DENY='{"event":"before-edit","space":"acme","decision":"deny","reason":"r","text":"blocked","actions":[],"guard":{}}'

# --- agm's hook ---------------------------------------------------------------------------------

@test "agm hook: the runner's deny (exit 1, its whole object) is a deny" {
  stub_agm 1 "$DENY"
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<< "$output")" = deny ]
  [ "$(jq -r .hookSpecificOutput.permissionDecisionReason <<< "$output")" = blocked ]
}

@test "agm hook: started on macOS's /bin/bash, it runs on the floor's bash and its deny stands" {
  [[ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" -lt 5 ]] || skip "/bin/bash is bash 5 here"
  stub_agm 1 "$DENY"
  _ANFS_BASH_CANDIDATES="$BASH" run /bin/bash "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<< "$output")" = deny ]
}

@test "agm hook: no bash 5 to re-exec under (bash.sh's 69), or no library, is nothing" {
  stub_agm 1 "$DENY"
  if [[ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" -lt 5 ]]; then
    _ANFS_BASH_CANDIDATES="" run --separate-stderr /bin/bash "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
    [ "$status" -eq 0 ] && [ -z "$output" ]
    [[ "$stderr" == *"needs bash 5.2 or newer"* ]]
  fi
  ANFS_LIB="$BATS_TEST_TMPDIR/none" run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "agm hook: a deny with another exit, partial output or garbage is nothing" {
  stub_agm 0 "$DENY"
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
  stub_agm 2 "$DENY"
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
  stub_agm 1 '{"event":"before-edit","space":"acme","decision":"deny","reason":"r","text":"blocked"'
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
  stub_agm 1 'agm: error: "decision":"deny","text":"x"'
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "agm hook: agm missing, crashing (139) or failing to load (69): exit 0, nothing" {
  # missing: neither on PATH nor in ~/.local/bin (claude_setup links core's there: the real agm,
  # whose guard fails closed with no wsm to find the spaces, anfs-h054w)
  rm -f "$HOME/.local/bin/agm"
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
  stub_agm 139 ""
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
  stub_agm 69 ""
  run "$AHOOK" start < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "agm hook: agm and wsm off PATH: ~/.local/bin's, else the package root's bin, the root anfs.local.env's (anfs-walj8)" {
  local root="$HOME/.local/share/anfs/extensions" t calls="$BATS_TEST_TMPDIR/calls"
  rm -f "$HOME/.local/bin/agm" "$HOME/.local/bin/wsm" "$BATS_TEST_TMPDIR/bin/agm" "$BATS_TEST_TMPDIR/bin/wsm"
  [ -z "$(type -P agm)" ] && [ -z "$(type -P wsm)" ]
  mkdir -p "$root/.local/bin"
  for t in agm wsm; do
    printf '#!/usr/bin/env bash\necho "root %s $*" >> "%s"\n' "$t" "$calls" > "$root/.local/bin/$t"
    chmod +x "$root/.local/bin/$t"
  done
  # a new machine's root: anfs setup writes it in anfs.local.env, not the environment
  unset ANFS_PACKAGE_ROOT
  echo "ANFS_PACKAGE_ROOT=$root" >> "$ANFS_CONFIG_HOME/anfs.local.env"
  run "$AHOOK" start < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ]
  grep -q '^root wsm exec$' "$calls" || { cat "$calls"; false; }
  grep -q "^root agm hook run start --json --dir $HOME" "$calls"
  : > "$calls"
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ]
  grep -q "^root agm hook run before-edit --json -- $HOME/repo/a$" "$calls" || { cat "$calls"; false; }
  # the home's bin wins over the root's
  printf '#!/usr/bin/env bash\necho "home agm $*" >> "%s"\n' "$calls" > "$HOME/.local/bin/agm"
  chmod +x "$HOME/.local/bin/agm"
  : > "$calls"
  run "$AHOOK" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ]
  [ "$(cat "$calls")" = "home agm hook run before-edit --json -- $HOME/repo/a" ] || { cat "$calls"; false; }
}

@test "agm hook: start's text only from the runner's whole object" {
  stub_agm 0 '{"event":"start","space":"acme","dir":"/x","decision":"note","reason":null,"text":"ctx","actions":[]}'
  run "$AHOOK" start < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.additionalContext <<< "$output")" = ctx ]
  stub_agm 0 '{"event":"start","space":"acme","text":"ctx"'
  run "$AHOOK" start < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "agm hook: an error in the hook itself exits 0 (the EXIT trap)" {
  local h="$BATS_TEST_TMPDIR/broken-hook"
  # the hook with a fatal error after its trap: an unknown command that exits 2
  sed 's|^HOOK_ENTRY="\${1:-}"$|HOOK_ENTRY="${1:-}"; exit 2|' "$AHOOK" > "$h"
  chmod +x "$h"
  grep -q 'exit 2$' "$h"
  run "$h" before-edit < <(edit_input "$HOME/repo/a")
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

# --- wsm's hook (the coordinator's) -------------------------------------------------------------

# broken_lib <file> <line>: a copy of core's libraries with <line> appended to <file>, as ANFS_LIB
broken_lib() {
  local d="$BATS_TEST_TMPDIR/brokenlib"
  rm -rf "$d"; cp -RL "$ANFS_LIB" "$d"
  printf '%s\n' "$2" >> "$d/$1"
  export ANFS_LIB="$d"
}

@test "wsm hook: a library that exits 2 while loading does not block the prompt" {
  broken_lib lease.sh 'exit 2'
  cd "$ORGS/acme/spaces"
  run "$HOOK" prompt < <(prompt_input)
  [ "$status" -eq 0 ]
}

@test "wsm hook: a crash inside an entry (exit 2 from a library function) is 0" {
  broken_lib lease.sh 'anfs_event_space_at() { exit 2; }'
  cd "$ORGS/acme/spaces"
  run "$HOOK" prompt < <(prompt_input)
  [ "$status" -eq 0 ]
  run "$HOOK" session-start < <(prompt_input)
  [ "$status" -eq 0 ]
  run "$HOOK" listen --max 5 < <(prompt_input)
  [ "$status" -eq 0 ]
}

@test "wsm hook: no bash 5 to re-exec under (bash.sh's 69) is 0" {
  [[ "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" -lt 5 ]] || skip "/bin/bash is bash 5 here"
  cd "$ORGS/acme/spaces"
  _ANFS_BASH_CANDIDATES="" run /bin/bash "$HOOK" prompt < <(prompt_input)
  [ "$status" -eq 0 ]
}

@test "wsm hook: no library at all is 0" {
  export ANFS_LIB="$BATS_TEST_TMPDIR/none"
  cd "$ORGS/acme/spaces"
  run "$HOOK" prompt < <(prompt_input)
  [ "$status" -eq 0 ] && [ -z "$output" ]
}
