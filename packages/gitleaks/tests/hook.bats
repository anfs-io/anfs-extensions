#!/usr/bin/env bats
# anfs/gitleaks's pre-commit piece (anfs.d/gitleaks/hooks/pre-commit; anfs-vjo8e), through core's
# git hook runner, in a temp repo whose core.hooksPath is the runner: a staged fake token refused
# (its file, line, rule and fingerprint said, never its value), its fingerprint in .gitleaksignore
# passes, a secret already in history is not scanned again, no gitleaks passes with one line, a
# scan that fails passes with one line. A temp HOME; the real gitleaks (mise's, or on PATH) linked
# first on PATH, so nothing reaches the network.
#
#   bats packages/gitleaks/tests/hook.bats </dev/null

bats_require_minimum_version 1.5.0

unset ANFS_JOB _ANFS_JOB_SAID  # a person's ANFS_JOB never reaches a test (lib/anfs/job.sh)
unset ANFS_RUN ANFS_ACTOR ANFS_SPACE ANFS_EVENT_SPOOL_DIR AI_AGENT $(for _p in ${_ANFS_TEST_UNSET:-}; do compgen -v "$_p"; done)

# a tool's binary, not mise's shim (which reads the person's mise config)
_real() {
  local p
  p=$(command -v "$1" 2>/dev/null) || return 1
  if [[ "$p" == */mise/shims/* ]]; then p=$(mise which "$1" 2>/dev/null) || return 1; fi
  [[ -x "$p" ]] && printf '%s\n' "$p"
}

setup() {
  local beside="$BATS_TEST_DIRNAME/../../../../kernel/distro/lib/anfs"
  LIB="${ANFS_TEST_LIB:-$beside}"
  [[ -f "$LIB/git-hooks/run" ]] || skip "no core library with git-hooks/run at $LIB"
  LIB=$(cd -P "$LIB" && pwd -P)
  GITLEAKS=$(_real gitleaks) || GITLEAKS=""
  JQ=$(_real jq) || JQ=""
  [[ -n "$JQ" ]] || skip "no jq"
  T=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_DATA_HOME="$T/home/.local/share"
  export XDG_STATE_HOME="$T/home/.local/state" XDG_CACHE_HOME="$T/home/.cache" ANFS_LIB="$LIB"
  [[ "$HOME" == "$T"/* ]] || return 1
  unset ANFS_DATA_HOME ANFS_CONFIG_HOME ANFS_STATE_HOME ANFS_CACHE_HOME GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML
  export ANFS_LOG=off ANFS_EVENT_LOG=off GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=t@t
  # the runner runs this package's piece alone: no tool's check, no other piece
  export _ANFS_GIT_CHECKERS= _ANFS_HOOKS_PIECES="$T/pieces"
  mkdir -p "$HOME" "$T/bin" "$T/pieces"
  ln -s "$(cd -P "$BATS_TEST_DIRNAME/../home/.local/lib/anfs.d/gitleaks" && pwd -P)" "$T/pieces/gitleaks"
  ln -s "$JQ" "$T/bin/jq"
  [[ -z "$GITLEAKS" ]] || ln -s "$GITLEAKS" "$T/bin/gitleaks"
  export PATH="$T/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
  git init -q -b main "$T/r"
  cd "$T/r"
  git config core.hooksPath "$LIB/git-hooks"
  echo hi > a.txt
  git add a.txt
  git commit -q -m init
  # a fake GitHub token, made here so no line of this file is one (never a real credential)
  TOKEN="ghp_""8f3KqZ7wR2mXv9LpT4nB6yH1cJ5dS0aE3gUi"
}

need_gitleaks() {
  [[ -n "$GITLEAKS" ]] || skip "no gitleaks (mise install gitleaks)"
  [ "$(command -v gitleaks)" = "$T/bin/gitleaks" ]
}

stage_token() {
  printf 'token = "%s"\n' "$TOKEN" > "${1:-cfg.txt}"
  git add "${1:-cfg.txt}"
}

@test "a staged fake token: refused, its file, line, rule and fingerprint said, never its value" {
  need_gitleaks
  stage_token
  run --separate-stderr git commit -q -m leak
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"gitleaks: 1 secret in the staged changes: commit refused"* ]] || { echo "$stderr"; false; }
  [[ "$stderr" == *"cfg.txt:1  github-pat  (fingerprint cfg.txt:github-pat:1)"* ]]
  [[ "$stderr" == *".gitleaksignore"* ]]
  [[ "$stderr$output" != *"$TOKEN"* ]]
  [[ "$stderr$output" != *"8f3KqZ7w"* ]]
  # nothing was committed
  [ "$(git rev-list --count HEAD)" = 1 ]
}

@test "its fingerprint in the repository's .gitleaksignore: the commit goes" {
  need_gitleaks
  echo "cfg.txt:github-pat:1" > .gitleaksignore
  git add .gitleaksignore
  stage_token
  run --separate-stderr git commit -q -m accepted
  [ "$status" -eq 0 ] || { echo "$stderr"; false; }
  [ -z "$stderr" ]
  [ "$(git rev-list --count HEAD)" = 2 ]
}

@test "the staged changes only: a secret already in history is not scanned again; a clean commit says nothing" {
  need_gitleaks
  stage_token
  git commit -q --no-verify -m "in history before the hook"
  echo clean > b.txt
  git add b.txt
  run --separate-stderr git commit -q -m clean
  [ "$status" -eq 0 ] || { echo "$stderr"; false; }
  [ -z "$stderr" ]
}

@test "off for one repository (anfs.hook.gitleaks off): not scanned" {
  need_gitleaks
  stage_token
  run --separate-stderr git -c anfs.hook.gitleaks=off commit -q -m off
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "no gitleaks: one line saying how to install it, and the commit goes" {
  rm -f "$T/bin/gitleaks"
  ! command -v gitleaks >/dev/null || skip "a gitleaks on the system's PATH: $(command -v gitleaks)"
  stage_token
  run --separate-stderr git commit -q -m without
  [ "$status" -eq 0 ]
  [ "$stderr" = "gitleaks: not installed, the staged changes are not scanned for secrets (ppm install anfs/gitleaks; mise install gitleaks)" ]
}

@test "a scan that fails (gitleaks' own exit 1): one line, and the commit goes" {
  rm -f "$T/bin/gitleaks"
  printf '#!/bin/sh\necho "FTL something broke" >&2\nexit 1\n' > "$T/bin/gitleaks"
  chmod +x "$T/bin/gitleaks"
  [ "$(command -v gitleaks)" = "$T/bin/gitleaks" ]
  stage_token
  run --separate-stderr git commit -q -m broken
  [ "$status" -eq 0 ]
  [ "$stderr" = "gitleaks: the scan failed (exit 1), the staged changes are not scanned for secrets: FTL something broke" ]
}

@test "fast: the piece on a staged change stays within its budget (2s)" {
  need_gitleaks
  for i in $(seq 1 50); do printf 'line %s\n' "$i" > "f$i.txt"; done
  git add f*.txt
  [[ -n "${EPOCHREALTIME:-}" ]] || skip "no EPOCHREALTIME (bash 5)"
  local start=${EPOCHREALTIME/[.,]/} end
  "$T/pieces/gitleaks/hooks/pre-commit"
  end=${EPOCHREALTIME/[.,]/}
  (( (end - start) / 1000 < 2000 ))
}
