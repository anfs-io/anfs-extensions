#!/usr/bin/env bats
# ovm cd: the command (help, completion, what it says without the shell function), `path` that
# it goes to (a document's directory for a document), and the function core's shell init gives ovm
# (anfs_complete reads its cd from __schema; _anfs_cd), sourced in bash and zsh the way core's
# packages/core/tests/cd.bats sources the core tools'.
# Run: bats packages/obsidian/tests/

load helper
setup() {
  ovm_setup
  OVM_SH="$BATS_TEST_DIRNAME/../home/.config/sh/20-tools/ovm.sh"
  # anfs.sh is anfs/core's, in the checkout of the libraries ovm_setup linked: distro/lib/anfs ->
  # packages/core/home/.config/sh
  ANFS_SH="$(cd "$HOME/.anfs-lib" && pwd -P)/../../../packages/core/home/.config/sh/10-lib/anfs.sh"
}

need_anfs_sh() { [[ -f "$ANFS_SH" ]] || skip "core's sh/10-lib/anfs.sh is not next to $HOME/.anfs-lib"; }

@test "cd: in help, needs the shell function, completes a vault" {
  vault notes
  run ovm help
  [[ "$output" == *"cd"*"Go to a vault"* ]]
  run ovm cd notes
  [ "$status" -eq 69 ]
  [[ "$output" == *'ovm cd needs the shell function: open a new shell (zsh: zsrc), or: cd "$(ovm path notes)"'* ]]
  run ovm __complete cd ""
  [ "$output" = "notes"$'\t'"~/vaults/notes" ]
}

@test "path --dir: a vault's path as is, a document's directory" {
  vault notes
  doc vaults/notes/prd/one.md aaaaaaaaaa PRD
  run ovm path --dir notes
  [ "$output" = "$HOME/vaults/notes" ]
  run ovm path --dir aaaaaaaaaa
  [ "$output" = "$HOME/vaults/notes/prd" ]
  run ovm path aaaaaaaaaa
  [ "$output" = "$HOME/vaults/notes/prd/one.md" ]
  cd vaults/notes/prd
  run ovm path --dir
  [ "$output" = "$HOME/vaults/notes" ]
}

# A stub ovm: its __schema (vault path, vault cd), and `vault path ARG` prints ok -> target (0),
# stale -> stale (3), else exits 4; `vault path` alone is the vault you are in (here)
stub_probe() {
  local T="$BATS_TEST_TMPDIR"
  mkdir -p "$HOME/.local/bin" "$T/target" "$T/stale" "$T/here"
  cat > "$HOME/.local/bin/ovm" <<STUB
#!/bin/sh
[ "\$1" = __schema ] && { echo '{"tool":"ovm","methods":[{"name":"ovm.vault.path","x-anfs-command":"path"},{"name":"ovm.vault.cd","x-anfs-command":"cd"}]}'; exit 0; }
[ "\$1 \$2" = "vault path" ] || { echo "ovm: \$*" >&2; exit 9; }
shift 2
case "\${1:-}" in
  "") echo "$T/here" ;;
  ok) echo "$T/target" ;;
  stale) echo "$T/stale"; echo "ovm: stale" >&2; exit 3 ;;
  *) echo "ovm: no \$1" >&2; exit 4 ;;
esac
STUB
  chmod +x "$HOME/.local/bin/ovm"
  local j; j=$(command -v jq) || skip "no jq"
  mkdir -p "$T/jq"; ln -sf "$j" "$T/jq/jq"
  cat > "$T/probe" <<PROBE
PATH="$HOME/.local/bin:$T/jq:/usr/bin:/bin"; unset CDPATH
[ -n "\${ZSH_VERSION:-}" ] && ANFS_CLI_SHELL=zsh || ANFS_CLI_SHELL=bash
_ANFS_SHELL_LIB="$ANFS_LIB"
. "${ANFS_SH%/*}/anfs-shell.sh"; . "$ANFS_SH"; . "$OVM_SH"
try() { cd "$HOME"; "\$@"; rc=\$?; echo "\$rc \$(pwd)"; }
try ovm cd ok; try ovm cd stale; try ovm cd nope; try ovm cd
PROBE
  printf '%s\n' "0 $T/target" "0 $T/stale" "4 $HOME" "0 $T/here" > "$T/expected"
}

@test "bash: the function goes through _anfs_cd to ovm vault path" {
  need_anfs_sh
  stub_probe
  run bash --norc --noprofile "$BATS_TEST_TMPDIR/probe"
  [ "$status" -eq 0 ]
  diff "$BATS_TEST_TMPDIR/expected" <(printf '%s\n' "$output" | grep -Ev '^ovm: ')
}

@test "zsh: the same" {
  need_anfs_sh
  command -v zsh >/dev/null || skip "no zsh"
  stub_probe
  run zsh -f "$BATS_TEST_TMPDIR/probe"
  [ "$status" -eq 0 ]
  diff "$BATS_TEST_TMPDIR/expected" <(printf '%s\n' "$output" | grep -Ev '^ovm: ')
}

@test "bash, the real ovm: a vault, a document's directory, the vault you are in, none outside one" {
  need_anfs_sh
  vault notes
  doc vaults/notes/prd/one.md aaaaaaaaaa PRD
  mkdir -p "$HOME/.local/bin" elsewhere
  ln -s "$OVM" "$HOME/.local/bin/ovm"
  run bash --norc --noprofile -c "
    PATH=\"$HOME/.local/bin:\$PATH\" ANFS_CLI_SHELL=bash _ANFS_SHELL_LIB=\"$ANFS_LIB\"; unset CDPATH
    . \"${ANFS_SH%/*}/anfs-shell.sh\"; . \"$ANFS_SH\"; . \"$OVM_SH\"
    try() { cd \"\$1\"; shift; \"\$@\" 2>/dev/null; echo \"\$? \$(pwd)\"; }
    try \"$HOME\" ovm cd notes; try \"$HOME\" ovm cd aaaaaaaaaa
    try \"$HOME/vaults/notes/prd\" ovm cd; try \"$HOME/elsewhere\" ovm cd
    try \"$HOME\" ovm path notes"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "0 $HOME/vaults/notes" ]
  [ "${lines[1]}" = "0 $HOME/vaults/notes/prd" ]
  [ "${lines[2]}" = "0 $HOME/vaults/notes" ]
  [ "${lines[3]}" = "1 $HOME/elsewhere" ]
  [ "${lines[4]}" = "$HOME/vaults/notes" ]
}
