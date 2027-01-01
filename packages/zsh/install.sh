# zsh

# anfs/zsh takes over the shell where its files are linked into the home (the old layout): its
# ~/.zshenv sets ZDOTDIR to ~/.config/zsh, so zsh reads its .zprofile and .zshrc there, not yours.
# Your ~/.zshenv is in its way (the install would stop on it as a conflict, and -f only moves it to
# ppm's backup), and your ~/.zprofile and ~/.zshrc would be read no more: each is moved aside,
# beside it as <file>.pre-anfs, never lost (anfs-h8y1b Q3), and remove puts the newest back.
# Under a package root (a new machine's, anfs-u2r9o) this package's files go into the root, not the
# home: your files stay where they are, with anfs's line in ~/.zshrc (install.sh's block), and the
# bands reach the shell through anfs shell init. One an earlier install moved aside there is put
# back. anfs/bash does the same for bash's.
ZSH_HOME_FILES=".zshenv .zprofile .zshrc"

_zsh_in_root() { declare -F ppm_extensions >/dev/null && ppm_extensions; }

pre_install() {
  local f saved moved=""
  if _zsh_in_root; then
    _zsh_restore
    return 0
  fi
  for f in $ZSH_HOME_FILES; do
    [[ -e "$HOME/$f" && ! -L "$HOME/$f" ]] || continue
    # Never clobber an earlier backup: the next after the newest, so the highest is the latest
    saved=$(_zsh_backup_next "$f")
    mv "$HOME/$f" "$saved"
    moved="${moved:+$moved, }$f -> $(basename "$saved")"
  done
  [[ -z "$moved" ]] || user_message "Moved your zsh files aside (anfs/zsh's are read instead; removing it puts them back): $moved"
}

post_install() {
  # The login shell when ANFS_PPM_LOGIN_SHELL is zsh (ppm.env; the default)
  ppm_login_shell zsh "$(command -v zsh)"
}

# The backups of ~/<f> this package made, oldest first: <f>.pre-anfs, then <f>.pre-anfs.<n> by n
_zsh_backups() {
  local f="$1" b
  [[ ! -e "$HOME/$f.pre-anfs" ]] || printf '%s\n' "$HOME/$f.pre-anfs"
  for b in "$HOME/$f.pre-anfs."*; do
    [[ -e "$b" && "${b##*.}" =~ ^[0-9]+$ ]] || continue
    printf '%s\t%s\n' "${b##*.}" "$b"
  done | sort -n | cut -f2
}

# Where the next backup of ~/<f> goes: <f>.pre-anfs, else one past the newest
_zsh_backup_next() {
  local f="$1" newest n
  newest=$(_zsh_backups "$f" | tail -n 1)
  if [[ -z "$newest" ]]; then printf '%s\n' "$HOME/$f.pre-anfs"; return 0; fi
  n=${newest##*.pre-anfs}
  n=${n#.}
  printf '%s\n' "$HOME/$f.pre-anfs.$(( ${n:-0} + 1 ))"
}

# Each of the home's files that is not there: its newest backup put back (the highest
# .pre-anfs.<n>, else .pre-anfs), the older ones left
_zsh_restore() {
  local f newest
  for f in $ZSH_HOME_FILES; do
    [[ ! -e "$HOME/$f" && ! -L "$HOME/$f" ]] || continue
    newest=$(_zsh_backups "$f" | tail -n 1)
    [[ -n "$newest" ]] || continue
    mv "$newest" "$HOME/$f"
    user_message "Restored your $f (from $(basename "$newest"))"
  done
}

# Once this package's links are gone, your files put back: zsh reads your ~/.zshenv, ~/.zprofile
# and ~/.zshrc again. The login shell is left as it is (zsh is the distro's, or macOS's own).
post_remove() {
  _zsh_restore
}
