#!/usr/bin/env bats
# sh/20-tools/fnox.sh: the generated global config, fnox_wrap and fnox.loaded (ADR anfs-001).
# Each case runs a small script under bash 5.2+ (Homebrew's when present) and under `zsh -f`, and
# expects the same output from each. A stub `fnox` on PATH serves values from a file; a stub `gh`
# prints its argv and whether GH_TOKEN reached it. No secret store is touched.
# Run: bats packages/fnox/tests/wrap.bats

setup() {
  PKG="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  FNOX_SH="$PKG/home/.config/sh/20-tools/fnox.sh"
  # anfs/core's hooks: ANFS_TEST_LIB's checkout (its lib/anfs), else the installed one
  HOOKS="$HOME/.config/sh/10-lib/anfs-hooks.sh"
  [ -z "${ANFS_TEST_LIB:-}" ] || HOOKS="$ANFS_TEST_LIB/../../../packages/core/home/.config/sh/10-lib/anfs-hooks.sh"
  [ -f "$HOOKS" ] || skip "anfs/core's anfs-hooks.sh is not at $HOOKS"
  # anfs/core's anfs-shell.sh beside it (anfs_complete, which the rc's 10-lib/ band defines)
  SHELL_LIB="${HOOKS%/*}/anfs-shell.sh"
  [ -f "$SHELL_LIB" ] || skip "anfs/core's anfs-shell.sh is not at $SHELL_LIB"
  S="$BATS_TEST_TMPDIR/script"
  E="$BATS_TEST_TMPDIR/expected"
  STUB="$BATS_TEST_TMPDIR/bin"
  T="$BATS_TEST_TMPDIR/t"
  mkdir -p "$STUB" "$T/config/fnox" "$T/state" "$T/home" "$T/data" "$T/cache"
  echo '[daemon]' > "$T/config/fnox/config.toml"
  # fnox: `--if-missing error get VAR` prints VAR's line of $FNOX_VALUES (VAR=value), else fails;
  # `list` prints a table of $FNOX_DECLARED's names. Each call is logged. FNOX_HANG=<get|list>:
  # that command never answers (its pid in $FNOX_HUNG), as a store waiting on an approval would.
  cat > "$STUB/fnox" <<'EOF'
#!/bin/sh
echo "fnox $*" >> "$FNOX_LOG"
while :; do
  case $1 in --if-missing) shift 2 ;; --no-color | --non-interactive) shift ;; *) break ;; esac
done
if [ "$1" = "${FNOX_HANG:-}" ]; then echo $$ >> "$FNOX_HUNG"; exec sleep 300; fi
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
  cat > "$STUB/gh" <<'EOF'
#!/bin/sh
echo "gh: $* token=${GH_TOKEN-unset}"
exit "${GH_STATUS:-0}"
EOF
  chmod +x "$STUB/fnox" "$STUB/gh"
  export FNOX_LOG="$BATS_TEST_TMPDIR/fnox.log" FNOX_VALUES="$BATS_TEST_TMPDIR/values" FNOX_HUNG="$BATS_TEST_TMPDIR/hung"
  export FNOX_DECLARED=GH_TOKEN
  echo 'GH_TOKEN=tok en' > "$FNOX_VALUES"
  : > "$FNOX_LOG"
  BASH5=bash
  [ -x "${HOMEBREW_PREFIX:-/nonexistent}/bin/bash" ] && BASH5="$HOMEBREW_PREFIX/bin/bash"
}

# The script on stdin, after lines that set $hooks and $fnox_sh (the files to source), a temp
# HOME and every XDG dir inside the test's directory
script() {
  {
    printf 'hooks=%q; fnox_sh=%q; . %q\n' "$HOOKS" "$FNOX_SH" "$SHELL_LIB"
    printf 'export HOME=%q XDG_CONFIG_HOME=%q XDG_STATE_HOME=%q XDG_DATA_HOME=%q XDG_CACHE_HOME=%q\n' \
      "$T/home" "$T/config" "$T/state" "$T/data" "$T/cache"
    # no session's organisation (tests/org.bats has it): the real anfs on PATH is never asked
    printf 'unset FNOX_CONFIG_DIR FNOX_DAEMON_SOCKET_DIR GH_TOKEN ANFS_AGM_SESSION_NAME ANFS_FNOX_WRAP_TIMEOUT ANFS_SPACE\n'
    cat
  } > "$S"
}

expect() {
  cat > "$E"
}

# Run the script under bash and zsh; each one's output (stdout and stderr) must be the expected.
# The state dir starts empty for each shell.
both() {
  local sh out
  "$BASH5" -c '[ "${BASH_VERSINFO[0]}${BASH_VERSINFO[1]}" -ge 52 ]' || skip "$BASH5 is older than 5.2"
  command -v zsh >/dev/null || skip "no zsh"
  for sh in bash zsh; do
    rm -rf "$T/state"; mkdir -p "$T/state"
    if [ "$sh" = bash ]; then
      out=$(PATH="$STUB:$PATH" "$BASH5" --norc --noprofile "$S" 2>&1)
    else
      out=$(PATH="$STUB:$PATH" zsh -f "$S" 2>&1)
    fi
    if [ "$out" != "$(cat "$E")" ]; then
      echo "under $sh:"
      diff <(printf '%s\n' "$out") "$E"
      return 1
    fi
  done
}

@test "a wrapped command gets the secret; the shell never has it" {
  script <<'SH'
. "$hooks"; . "$fnox_sh"
fnox_wrap gh GH_TOKEN
GH_STATUS=4 gh api user
echo "ret=$? shell=${GH_TOKEN-unset} exported=$(printenv GH_TOKEN || echo no)"
SH
  expect <<'OUT'
gh: api user token=tok en
ret=4 shell=unset exported=no
OUT
  both
}

@test "fnox_wrap chains to the function the command was, and wrapping again is a no-op" {
  script <<'SH'
. "$hooks"; . "$fnox_sh"
gh() { echo "mine: $* token=${GH_TOKEN-unset}"; return 3; }
fnox_wrap gh GH_TOKEN
fnox_wrap gh GH_TOKEN
gh pr list
echo "ret=$?"
SH
  expect <<'OUT'
mine: pr list token=tok en
ret=3
OUT
  both
}

@test "a declared secret that does not resolve warns once; the command runs without it" {
  : > "$FNOX_VALUES"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
fnox_wrap gh GH_TOKEN
gh one
gh two
SH
  expect <<'OUT'
fnox: GH_TOKEN did not resolve; gh runs without it (fnox check says why)
gh: one token=unset
gh: two token=unset
OUT
  both
}

@test "a secret no config declares is skipped quietly" {
  : > "$FNOX_VALUES"
  export FNOX_DECLARED=OTHER
  script <<'SH'
. "$hooks"; . "$fnox_sh"
fnox_wrap gh GH_TOKEN
gh status
SH
  expect <<'OUT'
gh: status token=unset
OUT
  both
}

@test "<CMD>__<VAR> is used when declared, else <VAR>, and exported as <VAR>" {
  printf 'GH_TOKEN=plain\nGH__GH_TOKEN=for gh\nCLAUDE_CODE__GH_TOKEN=for claude-code\n' > "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN GH__GH_TOKEN CLAUDE_CODE__GH_TOKEN"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
claude-code() { echo "cc: token=${GH_TOKEN-unset} prefixed=${CLAUDE_CODE__GH_TOKEN-unset}"; }
glab() { echo "glab: token=${GH_TOKEN-unset}"; }
fnox_wrap gh GH_TOKEN
fnox_wrap claude-code GH_TOKEN
fnox_wrap glab GH_TOKEN
gh x
claude-code
glab
SH
  expect <<'OUT'
gh: x token=for gh
cc: token=for claude-code prefixed=unset
glab: token=plain
OUT
  both
}

@test "a declared prefixed name that does not resolve warns; the plain value is not used instead" {
  printf 'GH_TOKEN=plain\n' > "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN GH__GH_TOKEN"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
fnox_wrap gh GH_TOKEN
gh one
gh two
SH
  expect <<'OUT'
fnox: GH__GH_TOKEN did not resolve; gh runs without GH_TOKEN (fnox check says why)
gh: one token=unset
gh: two token=unset
OUT
  both
}

@test "wrapping again adds the new variables to one wrapper; a variable it has adds nothing" {
  printf 'GH_TOKEN=tok\nGH_HOST=host\n' > "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN GH_HOST"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
gh() { echo "mine: token=${GH_TOKEN-unset} host=${GH_HOST-unset}"; }
fnox_wrap gh GH_TOKEN
fnox_wrap gh GH_HOST GH_TOKEN
fnox_wrap gh GH_TOKEN
gh
typeset -f gh | grep -o '_fnox_wrap_run.*--'
typeset -f _fnox_next_gh | grep -c mine
SH
  expect <<'OUT'
mine: token=tok host=host
_fnox_wrap_run gh GH GH_TOKEN GH_HOST --
1
OUT
  both
}

@test "one fnox list per call; an undeclared name is never fetched" {
  export FNOX_DECLARED="GH_TOKEN"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
fnox_wrap gh GH_TOKEN GH_HOST
gh x >/dev/null
SH
  expect </dev/null
  both
  [ "$(cat "$FNOX_LOG")" = "$(printf 'fnox --no-color list --sources\nfnox --if-missing error get GH_TOKEN\n%.0s' 1 2)" ]
}

@test "in a session agm started, a fnox that never answers: the command starts within the bound, saying what it lacks" {
  printf 'GH_TOKEN=tok\nGH_HOST=host\n' > "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN GH_HOST" FNOX_HANG=get
  script <<'SH'
. "$hooks"; . "$fnox_sh"
export ANFS_AGM_SESSION_NAME=acmeid-abcd ANFS_FNOX_WRAP_TIMEOUT=1
fnox_wrap gh GH_TOKEN GH_HOST
s=$SECONDS
gh x
[ $((SECONDS - s)) -le 5 ] && echo "within the bound"
SH
  expect <<'OUT'
fnox: the secrets store did not answer within 1s; gh starts without GH_TOKEN GH_HOST (an approval or unlock may be waiting on this computer's screen; fnox check says why)
gh: x token=unset
within the bound
OUT
  both
  # never prompting, asked once: the second name is not asked of a store that does not answer
  [ "$(grep -c ' get ' "$FNOX_LOG")" -eq 2 ]
  grep -q '^fnox --non-interactive --if-missing error get --timeout 1 GH_TOKEN$' "$FNOX_LOG"
  # the fnox it waited on is ended, not left waiting
  local p; for p in $(cat "$FNOX_HUNG"); do ! kill -0 "$p" 2>/dev/null; done
}

@test "in a session agm started, a fnox whose listing never answers: the command starts without its secrets" {
  export FNOX_HANG=list
  script <<'SH'
. "$hooks"; . "$fnox_sh"
export ANFS_AGM_SESSION_NAME=acmeid-abcd ANFS_FNOX_WRAP_TIMEOUT=1
fnox_wrap gh GH_TOKEN
gh x
SH
  expect <<'OUT'
fnox: the secrets store did not answer within 1s; gh starts without its secrets (an approval or unlock may be waiting on this computer's screen; fnox check says why)
gh: x token=unset
OUT
  both
  ! grep -q ' get ' "$FNOX_LOG"
}

@test "in a session agm started, a fnox that fails fast: warns once, the command runs; a value it has is used" {
  printf 'GH_HOST=host\n' > "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN GH_HOST"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
gh() { echo "gh: token=${GH_TOKEN-unset} host=${GH_HOST-unset}"; }
fnox_wrap gh GH_TOKEN GH_HOST
ANFS_AGM_SESSION_NAME=acmeid-abcd gh
SH
  expect <<'OUT'
fnox: GH_TOKEN did not resolve; gh runs without it (fnox check says why)
gh: token=unset host=host
OUT
  both
  # the default bound, 10s, and no prompt
  grep -q '^fnox --non-interactive --if-missing error get --timeout 10 GH_HOST$' "$FNOX_LOG"
}

@test "--own: only <CMD>__<VAR> is asked for, never the shared <VAR>; wrapping again keeps it" {
  printf 'GH_TOKEN=shared\nGH_HOST=shared host\nGH__GH_HOST=its host\n' > "$FNOX_VALUES"
  export FNOX_DECLARED="GH_TOKEN GH_HOST GH__GH_HOST"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
gh() { echo "gh: token=${GH_TOKEN-unset} host=${GH_HOST-unset}"; }
fnox_wrap gh --own GH_TOKEN
gh
fnox_wrap gh GH_HOST
gh
typeset -f gh | grep -o '_fnox_wrap_run.*--'
SH
  expect <<'OUT'
gh: token=unset host=unset
gh: token=unset host=its host
_fnox_wrap_run gh GH --own GH_TOKEN GH_HOST --
OUT
  both
  ! grep -q 'get GH_TOKEN$' "$FNOX_LOG"
}

@test "without fnox on PATH the command runs as it is" {
  rm "$STUB/fnox"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
fnox_wrap gh GH_TOKEN
gh status
echo "ret=$?"
SH
  expect <<'OUT'
gh: status token=unset
ret=0
OUT
  both
}

@test "fnox.loaded reaches handlers added before and after the snippet" {
  script <<'SH'
. "$hooks"
early() { fnox_wrap gh GH_TOKEN; echo early; }
anfs_hook_add fnox.loaded early
. "$fnox_sh"
late() { echo late; }
anfs_hook_add fnox.loaded late
type gh | sed -n '1{s/ from .*//;s/shell function/function/;p;}'
gh x
SH
  expect <<'OUT'
early
late
gh is a function
gh: x token=tok en
OUT
  both
}

@test "without the package's config nothing is defined and fnox.loaded never runs" {
  rm "$T/config/fnox/config.toml"
  script <<'SH'
. "$hooks"
h() { echo called; }
anfs_hook_add fnox.loaded h
. "$fnox_sh"
command -v fnox_wrap >/dev/null || echo "no fnox_wrap"
echo "dir=${FNOX_CONFIG_DIR-unset}"
SH
  expect <<'OUT'
no fnox_wrap
dir=unset
OUT
  both
}

@test "the generated config imports config.toml, then each package file; rewritten only on change" {
  printf '[secrets]\n' > "$T/config/fnox/git.toml"
  printf '[secrets]\n' > "$T/config/fnox/a-nvim.toml"
  ln -s "$T/config/fnox/missing.toml" "$T/config/fnox/dangling.toml"
  script <<'SH'
. "$hooks"; . "$fnox_sh"
echo "dir=${FNOX_CONFIG_DIR#$XDG_STATE_HOME/} sock=${FNOX_DAEMON_SOCKET_DIR#$XDG_STATE_HOME/}"
sed -n '/^import/,$p' "$FNOX_CONFIG_DIR/config.toml" | sed "s|$XDG_CONFIG_HOME|C|"
touch -t 200001010000 "$FNOX_CONFIG_DIR/config.toml"
. "$fnox_sh"
[ -n "$(find "$FNOX_CONFIG_DIR/config.toml" -newer "$XDG_CONFIG_HOME/fnox/config.toml")" ] || echo unchanged
printf '[secrets]\n' > "$XDG_CONFIG_HOME/fnox/z.toml"
. "$fnox_sh"
grep -c '\.toml",' "$FNOX_CONFIG_DIR/config.toml"
rm "$XDG_CONFIG_HOME/fnox/z.toml"
SH
  expect <<'OUT'
dir=fnox sock=fnox/daemon
import = [
  "C/fnox/config.toml",
  "C/fnox/a-nvim.toml",
  "C/fnox/git.toml",
]
unchanged
4
OUT
  both
}

@test "a tool's drop-in in imports.d is imported after the package files; a dangling one is skipped" {
  printf '[secrets]\n' > "$T/config/fnox/git.toml"
  script <<'SH'
. "$hooks"
mkdir -p "$XDG_STATE_HOME/fnox/imports.d"
printf '[providers.roteoh]\ntype = "1password"\n' > "$XDG_STATE_HOME/fnox/imports.d/vsm.toml"
ln -s "$XDG_STATE_HOME/fnox/imports.d/gone.toml" "$XDG_STATE_HOME/fnox/imports.d/dangling.toml"
. "$fnox_sh"
sed -n '/^import/,$p' "$FNOX_CONFIG_DIR/config.toml" | sed "s|$XDG_CONFIG_HOME|C|; s|$XDG_STATE_HOME|S|"
rm "$XDG_STATE_HOME/fnox/imports.d/vsm.toml"
. "$fnox_sh"
grep -c 'imports.d/.*\.toml",' "$FNOX_CONFIG_DIR/config.toml" || true
SH
  expect <<'OUT'
import = [
  "C/fnox/config.toml",
  "C/fnox/git.toml",
  "S/fnox/imports.d/vsm.toml",
]
0
OUT
  both
}
