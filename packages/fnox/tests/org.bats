#!/usr/bin/env bats
# sh/20-tools/fnox.sh, the organisation first (anfs-2sdwe): with ANFS_SPACE set, a wrapped command
# asks the session's organisation for every name in one call (anfs secret export, the secrets
# contract), its value winning over the person's files; none there falls through quietly, 69 or 77
# is said once, and an answer with no value is remembered (names only) for ANFS_FNOX_ORG_TTL.
# Each case runs under bash 5.2+ and `zsh -f` and expects the same output. Stubs: `anfs` (secret
# export from a file of NAME=value lines, its argv logged), `fnox` (the person's files) and `gh`.
# PATH is the stubs and /usr/bin:/bin alone: no real anfs, fnox or secrets manager is reached.
# Run: bats packages/fnox/tests/org.bats </dev/null

setup() {
  PKG="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FNOX_SH="$PKG/home/.config/sh/20-tools/fnox.sh"
  HOOKS="$HOME/.config/sh/10-lib/anfs-hooks.sh"
  [ -z "${ANFS_TEST_LIB:-}" ] || HOOKS="$ANFS_TEST_LIB/../../../packages/core/home/.config/sh/10-lib/anfs-hooks.sh"
  [ -f "$HOOKS" ] || skip "anfs/core's anfs-hooks.sh is not at $HOOKS"
  S="$BATS_TEST_TMPDIR/script"
  E="$BATS_TEST_TMPDIR/expected"
  STUB="$BATS_TEST_TMPDIR/bin"
  T="$BATS_TEST_TMPDIR/t"
  mkdir -p "$STUB" "$T/config/fnox" "$T/state" "$T/home" "$T/data" "$T/cache"
  echo '[daemon]' > "$T/config/fnox/config.toml"
  # fnox, the person's files: `get VAR` prints VAR's line of $FNOX_VALUES; `list` the names of
  # $FNOX_DECLARED. Each call logged.
  cat > "$STUB/fnox" <<'EOF'
#!/bin/sh
echo "fnox $*" >> "$CALL_LOG"
while :; do
  case $1 in --if-missing) shift 2 ;; --no-color | --non-interactive) shift ;; *) break ;; esac
done
case $1 in
  get)
    [ "$2" != --timeout ] || shift 2
    line=$(grep "^$2=" "$FNOX_VALUES" 2>/dev/null) || { echo "Error: $2 not found" >&2; exit 1; }
    printf '%s\n' "${line#*=}" ;;
  list)
    echo " Key  Type"
    for k in $FNOX_DECLARED; do echo " $k  provider (personal)"; done ;;
  *) exit 1 ;;
esac
EOF
  # anfs: `secret export NAME...`, NAME=value and a NUL for each name of $ORG_VALUES (a value's
  # newline is \n there), 0 with one, else 1; ORG_EXIT=<n> exits so; ORG_HANG=1 never answers.
  # Its argv and ANFS_SECRETS_TIMEOUT logged, and ANFS_SPACE.
  cat > "$STUB/anfs" <<'EOF'
#!/usr/bin/env bash
echo "anfs $* (space ${ANFS_SPACE-} timeout ${ANFS_SECRETS_TIMEOUT-none})" >> "$CALL_LOG"
[[ "$1 $2" == "secret export" ]] || exit 64
shift 2
[[ -z "${ORG_HANG:-}" ]] || exec sleep 300
[[ -z "${ORG_EXIT:-}" ]] || { echo "anfs: exit $ORG_EXIT" >&2; exit "$ORG_EXIT"; }
n=0
for x in "$@"; do
  line=$(grep "^$x=" "$ORG_VALUES" 2>/dev/null) || continue
  v=${line#*=}
  printf '%s=%s\0' "$x" "${v//\\n/$'\n'}"
  n=$((n + 1))
done
(( n )) || { echo "anfs: none of them" >&2; exit 1; }
EOF
  cat > "$STUB/gh" <<'EOF'
#!/bin/sh
echo "gh: $* token=${GH_TOKEN-unset} key=${ANTHROPIC_API_KEY-unset}"
EOF
  ln -s "$STUB/gh" "$STUB/claude"
  chmod +x "$STUB/fnox" "$STUB/anfs" "$STUB/gh"
  export CALL_LOG="$BATS_TEST_TMPDIR/calls.log" FNOX_VALUES="$BATS_TEST_TMPDIR/values" ORG_VALUES="$BATS_TEST_TMPDIR/org"
  export FNOX_DECLARED=GH_TOKEN
  echo 'GH_TOKEN=mine-value' > "$FNOX_VALUES"
  echo 'GH_TOKEN=org-value' > "$ORG_VALUES"
  : > "$CALL_LOG"
  BASH5=bash
  [ -x "${HOMEBREW_PREFIX:-/nonexistent}/bin/bash" ] && BASH5="$HOMEBREW_PREFIX/bin/bash"
}

# The script on stdin, after a temp HOME and every XDG dir inside the test's directory; `calls`
# prints the calls logged since the last and starts again
script() {
  {
    printf 'hooks=%q; fnox_sh=%q\n' "$HOOKS" "$FNOX_SH"
    printf 'export HOME=%q XDG_CONFIG_HOME=%q XDG_STATE_HOME=%q XDG_DATA_HOME=%q XDG_CACHE_HOME=%q\n' \
      "$T/home" "$T/config" "$T/state" "$T/data" "$T/cache"
    printf 'unset FNOX_CONFIG_DIR FNOX_DAEMON_SOCKET_DIR GH_TOKEN ANFS_AGM_SESSION_NAME ANFS_FNOX_WRAP_TIMEOUT ANFS_FNOX_ORG_TTL ANFS_SECRETS_TIMEOUT\n'
    printf 'export ANFS_SPACE=anfs/technical\n'
    printf '[ "$(command -v anfs)" = %q ] || { echo "not the stub anfs"; exit 1; }\n' "$STUB/anfs"
    printf 'calls() { cat "$CALL_LOG"; : > "$CALL_LOG"; }\n'
    printf '. "$hooks"; . "$fnox_sh"\n'
    cat
  } > "$S"
}

expect() {
  cat > "$E"
}

# Under bash and zsh, each with an empty state dir, the output (stdout and stderr) the expected
both() {
  local sh out
  "$BASH5" -c '[ "${BASH_VERSINFO[0]}${BASH_VERSINFO[1]}" -ge 52 ]' || skip "$BASH5 is older than 5.2"
  command -v zsh >/dev/null || skip "no zsh"
  cp "$ORG_VALUES" "$ORG_VALUES.start"
  for sh in bash zsh; do
    rm -rf "$T/state"; mkdir -p "$T/state"
    : > "$CALL_LOG"
    cp "$ORG_VALUES.start" "$ORG_VALUES"
    if [ "$sh" = bash ]; then
      out=$(PATH="$STUB:/usr/bin:/bin" "$BASH5" --norc --noprofile "$S" 2>&1)
    else
      out=$(PATH="$STUB:/usr/bin:/bin" zsh -f "$S" 2>&1)
    fi
    if [ "$out" != "$(cat "$E")" ]; then
      echo "under $sh:"
      diff <(printf '%s\n' "$out") "$E"
      return 1
    fi
  done
}

# No value in the calls' argv, the state dir (the memo) or anywhere under the temp HOME
no_value_kept() {
  run grep -rlF -e org-value -e org-prefixed "$CALL_LOG" "$T"
  [ "$status" -eq 1 ]
}

@test "the organisation's value wins over the person's; one call for every name; the person's fnox not asked" {
  script <<'SH'
fnox_wrap gh GH_TOKEN
gh api user
echo "shell=${GH_TOKEN-unset}"
calls
SH
  expect <<'OUT'
gh: api user token=org-value key=unset
shell=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout none)
OUT
  both
  no_value_kept
}

@test "the organisation's <CMD>__<VAR> before its <VAR>, before the person's <CMD>__<VAR>; a value keeps its newline and =" {
  printf 'GH_TOKEN=org-value\nGH__GH_TOKEN=org-prefixed\\nsecond=line\n' > "$ORG_VALUES"
  echo 'GH__GH_TOKEN=mine-prefixed' >> "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN GH__GH_TOKEN"
  script <<'SH'
fnox_wrap gh GH_TOKEN
gh x
calls
SH
  expect <<'OUT'
gh: x token=org-prefixed
second=line key=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout none)
OUT
  both
  no_value_kept
}

@test "what the organisation lacks comes from the person's files, in the same run" {
  echo 'ANTHROPIC_API_KEY=mine-key' >> "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN ANTHROPIC_API_KEY"
  script <<'SH'
fnox_wrap gh GH_TOKEN ANTHROPIC_API_KEY
gh x
calls
SH
  expect <<'OUT'
gh: x token=org-value key=mine-key
anfs secret export GH__GH_TOKEN GH_TOKEN GH__ANTHROPIC_API_KEY ANTHROPIC_API_KEY (space anfs/technical timeout none)
fnox --no-color list --sources
fnox --if-missing error get ANTHROPIC_API_KEY
OUT
  both
}

@test "--own (claude): only <CMD>__<VAR> is asked of the organisation; its shared <VAR> is never used" {
  printf 'ANTHROPIC_API_KEY=org-value\n' > "$ORG_VALUES"
  script <<'SH'
fnox_wrap claude --own ANTHROPIC_API_KEY
claude
calls
echo CLAUDE__ANTHROPIC_API_KEY=org-prefixed > "$ORG_VALUES"
rm -r "$XDG_STATE_HOME/fnox/org"
claude
calls
SH
  expect <<'OUT'
gh:  token=unset key=unset
anfs secret export CLAUDE__ANTHROPIC_API_KEY (space anfs/technical timeout none)
fnox --no-color list --sources
gh:  token=unset key=org-prefixed
anfs secret export CLAUDE__ANTHROPIC_API_KEY (space anfs/technical timeout none)
OUT
  both
  no_value_kept
}

@test "no ANFS_SPACE: the organisation is never asked; exactly the person's files" {
  script <<'SH'
unset ANFS_SPACE
fnox_wrap gh GH_TOKEN
gh x
calls
ANFS_SPACE='' gh y
calls
SH
  expect <<'OUT'
gh: x token=mine-value key=unset
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
gh: y token=mine-value key=unset
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
OUT
  both
}

@test "none there (1): quiet, the person's value; not asked again within ANFS_FNOX_ORG_TTL; 0 asks every time" {
  : > "$ORG_VALUES"
  script <<'SH'
fnox_wrap gh GH_TOKEN
gh one
calls
gh two
calls
cat "$XDG_STATE_HOME/fnox/org/anfs+technical@gh" | sed 1d
ANFS_FNOX_ORG_TTL=0 gh three
calls
# a stale answer is asked again
printf '1\nGH__GH_TOKEN GH_TOKEN\n1\n' > "$XDG_STATE_HOME/fnox/org/anfs+technical@gh"
echo 'GH_TOKEN=org-value' > "$ORG_VALUES"
gh four
calls
[ -e "$XDG_STATE_HOME/fnox/org/anfs+technical@gh" ] || echo "memo gone"
SH
  expect <<'OUT'
gh: one token=mine-value key=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout none)
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
gh: two token=mine-value key=unset
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
GH__GH_TOKEN GH_TOKEN
1
gh: three token=mine-value key=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout none)
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
gh: four token=org-value key=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout none)
memo gone
OUT
  both
}

@test "unavailable (69) or locked (77): said once, one line; the person's value; remembered" {
  script <<'SH'
fnox_wrap gh GH_TOKEN
ORG_EXIT=69 gh one
ORG_EXIT=69 gh two
calls
rm -r "$XDG_STATE_HOME/fnox/org"
_fnox_wrap_warned=''
ORG_EXIT=77 ANFS_FNOX_ORG_TTL=0 gh three
ORG_EXIT=77 ANFS_FNOX_ORG_TTL=0 gh four
SH
  expect <<'OUT'
fnox: anfs's secrets are unavailable here; gh gets yours alone (anfs secret export GH__GH_TOKEN says why)
gh: one token=mine-value key=unset
gh: two token=mine-value key=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout none)
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
fnox: anfs's secrets are locked (no key here, or no answer in time); gh gets yours alone (anfs secret export GH__GH_TOKEN says why)
gh: three token=mine-value key=unset
gh: four token=mine-value key=unset
OUT
  both
}

@test "bounded (an agm session): the contract gets the wrapper's timeout; one that never answers is ended, said, and the command starts" {
  script <<'SH'
fnox_wrap gh GH_TOKEN
ANFS_AGM_SESSION_NAME=s1 gh one
calls
ANFS_FNOX_WRAP_TIMEOUT=1 ORG_HANG=1 gh two
calls | sed 's/^fnox --non-interactive/fnox/'
SH
  expect <<'OUT'
gh: one token=org-value key=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout 10)
fnox: anfs's secrets are locked (no key here, or no answer in time); gh gets yours alone (anfs secret export GH__GH_TOKEN says why)
gh: two token=mine-value key=unset
anfs secret export GH__GH_TOKEN GH_TOKEN (space anfs/technical timeout 1)
fnox --no-color list --sources
fnox --if-missing error get --timeout 1 GH_TOKEN
OUT
  SECONDS=0
  both
  (( SECONDS < 20 ))
}

@test "a space id or any ANFS_SPACE is the contract's to resolve; one it cannot key is asked, never remembered" {
  : > "$ORG_VALUES"
  script <<'SH'
fnox_wrap gh GH_TOKEN
ANFS_SPACE=k3x9q2m7p1 gh one
calls | cut -d'(' -f2
ANFS_SPACE='odd space' gh two
ANFS_SPACE='odd space' gh three
calls | grep -c '^anfs'
ls "$XDG_STATE_HOME/fnox/org"
SH
  expect <<'OUT'
gh: one token=mine-value key=unset
space k3x9q2m7p1 timeout none)
fnox --no-color list --sources
fnox --if-missing error get GH_TOKEN
gh: two token=mine-value key=unset
gh: three token=mine-value key=unset
2
k3x9q2m7p1@gh
OUT
  both
}
