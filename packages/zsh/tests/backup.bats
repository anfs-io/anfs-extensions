#!/usr/bin/env bats
# anfs/zsh's hooks and your own zsh files (anfs-h8y1b Q3): pre_install moves ~/.zshenv (in the
# package's way), ~/.zprofile and ~/.zshrc (read no more once its ZDOTDIR is set) aside as
# <file>.pre-anfs (the next past the newest .pre-anfs.<n> when there is one), post_remove puts the
# newest back once the package's link is gone; under a package root nothing of the home moves.
# install.sh sourced in a temp HOME with every XDG_* inside it. anfs setup offers the package,
# unchecked, naming what it takes over (package.yml's onboard.offer).
# Run: bats packages/zsh/tests/backup.bats </dev/null

setup() {
  PKG="$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)"
  T=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_DATA_HOME="$T/home/.local/share"
  export XDG_STATE_HOME="$T/home/.local/state" XDG_CACHE_HOME="$T/home/.cache"
  [ "$HOME" != /Users/robertroach ] || exit 1
  mkdir -p "$HOME"
  user_message() { printf 'msg %s\n' "$*"; }
  source "$PKG/install.sh"
}

@test "install over your ~/.zshenv and ~/.zshrc: each kept aside as .pre-anfs; remove puts them back as they were" {
  printf 'export EDITOR=vi\n' > "$HOME/.zshenv"
  printf 'PROMPT="mine "\n# >>> anfs >>>\neval x\n# <<< anfs <<<\n' > "$HOME/.zshrc"
  cp "$HOME/.zshenv" "$T/zshenv"; cp "$HOME/.zshrc" "$T/zshrc"
  run pre_install
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *".zshenv -> .zshenv.pre-anfs, .zshrc -> .zshrc.pre-anfs"* ]] || { echo "$output"; false; }
  [ ! -e "$HOME/.zshenv" ] && [ ! -e "$HOME/.zshrc" ]
  cmp "$HOME/.zshrc.pre-anfs" "$T/zshrc"
  # ppm links the package's ~/.zshenv; remove takes the link, then the hook puts yours back
  ln -s "$PKG/home/.zshenv" "$HOME/.zshenv"
  rm "$HOME/.zshenv"
  run post_remove
  [[ "$output" == *"Restored your .zshenv (from .zshenv.pre-anfs)"*"Restored your .zshrc (from .zshrc.pre-anfs)"* ]] || { echo "$output"; false; }
  cmp "$HOME/.zshenv" "$T/zshenv" && cmp "$HOME/.zshrc" "$T/zshrc"
  [ ! -e "$HOME/.zshenv.pre-anfs" ] && [ ! -e "$HOME/.zshrc.pre-anfs" ]
}

@test "a reinstall never clobbers a backup: the next .pre-anfs.<n>; the package's own link is never moved; remove puts the newest back" {
  echo first > "$HOME/.zprofile"
  pre_install
  echo second > "$HOME/.zprofile"
  ln -s "$PKG/home/.zshenv" "$HOME/.zshenv"
  run pre_install
  [[ "$output" == *".zprofile -> .zprofile.pre-anfs.1"* ]] || { echo "$output"; false; }
  [[ "$output" != *".zshenv ->"* ]]
  [ -L "$HOME/.zshenv" ]
  run post_remove
  [ "$(cat "$HOME/.zprofile")" = second ]
  [ "$(cat "$HOME/.zprofile.pre-anfs")" = first ]
  # the link there: left, and its backup-less name untouched
  [ -L "$HOME/.zshenv" ]
}

@test "under a package root (its files in the root, not the home): your files stay; one an earlier install moved aside is put back" {
  ppm_extensions() { return 0; }
  printf '# >>> anfs >>>\neval x\n# <<< anfs <<<\n' > "$HOME/.zshrc"
  run pre_install
  [ "$status" -eq 0 ] && [ -z "$output" ]
  grep -qx '# >>> anfs >>>' "$HOME/.zshrc"
  [ ! -e "$HOME/.zshrc.pre-anfs" ]
  mv "$HOME/.zshrc" "$HOME/.zshrc.pre-anfs"
  run pre_install
  [[ "$output" == *"Restored your .zshrc (from .zshrc.pre-anfs)"* ]] || { echo "$output"; false; }
  grep -qx '# >>> anfs >>>' "$HOME/.zshrc"
}

@test "anfs setup offers it, unchecked (onboard.offer): naming what it takes over" {
  run yq -r '.onboard.offer' "$PKG/package.yml"
  [ "$status" -eq 0 ]
  [[ "$output" == *ZDOTDIR*".zshrc"*prompt*aliases* ]] || { echo "$output"; false; }
}
