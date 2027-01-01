# bash

# bash's rc paths are fixed, so a distro's own ~/.bashrc (Debian and Fedora both ship one) sits
# exactly where this package links. Move it aside, beside it as .pre-anfs: otherwise the install
# stops on it as a conflict, and -f would only move it to ppm's backup. The user keeps the file
# and can copy anything they want into their own repo.
# ~/.profile is left alone, but note that shipping ~/.bash_profile stops bash login shells from
# reading it — .bashrc sets the base env (PATH, brew, XDG) itself for that reason.
# Under a package root (a new machine's, anfs-u2r9o) this package's rc files go into the root, not
# the home: the home's rc is the person's own, with anfs's line in it (install.sh's block), and it
# stays where it is (moved, it left the home with no rc at all: no anfs, no framework, no prompt
# of its own; anfs-ly8tf). One an earlier install moved aside there is put back.
_bash_in_root() { declare -F ppm_extensions >/dev/null && ppm_extensions; }

pre_install() {
  local f saved moved=""
  if _bash_in_root; then
    _bash_restore
    return 0
  fi
  for f in .bashrc .bash_profile .bash_login; do
    [[ -e "$HOME/$f" && ! -L "$HOME/$f" ]] || continue
    # Never clobber an earlier backup: the next after the newest, so the highest is the latest
    saved=$(_bash_backup_next "$f")
    mv "$HOME/$f" "$saved"
    moved="${moved:+$moved, }$f -> $(basename "$saved")"
  done
  [[ -z "$moved" ]] || user_message "Moved your existing bash config aside: $moved"
}

# The backups of ~/<f> this package made, oldest first: <f>.pre-anfs, then <f>.pre-anfs.<n> by n
_bash_backups() {
  local f="$1" b
  [[ ! -e "$HOME/$f.pre-anfs" ]] || printf '%s\n' "$HOME/$f.pre-anfs"
  for b in "$HOME/$f.pre-anfs."*; do
    [[ -e "$b" && "${b##*.}" =~ ^[0-9]+$ ]] || continue
    printf '%s\t%s\n' "${b##*.}" "$b"
  done | sort -n | cut -f2
}

# Where the next backup of ~/<f> goes: <f>.pre-anfs, else one past the newest
_bash_backup_next() {
  local f="$1" newest n
  newest=$(_bash_backups "$f" | tail -n 1)
  if [[ -z "$newest" ]]; then printf '%s\n' "$HOME/$f.pre-anfs"; return 0; fi
  n=${newest##*.pre-anfs}
  n=${n#.}
  printf '%s\n' "$HOME/$f.pre-anfs.$(( ${n:-0} + 1 ))"
}

# macOS only: on macOS the bash you want as a login shell is brew's 5.x — /bin/bash is 3.2.57 and
# Apple will never move off it (GPLv3). On Linux the distro bash is already 5.2+ and is the one to
# use: brew's Linux prefix is under /home, which may not be mounted when login runs (autofs, NFS);
# SELinux labels binaries there user_home_t rather than shell_exec_t; and brew may link its own
# glibc. anfs/zsh's package.yml makes the same call for the same reason, taking zsh from the
# distro so the login shell is a path in /etc/shells.
#
# ppm_login_shell makes it the login shell only when ANFS_PPM_LOGIN_SHELL is bash (ppm.env).
# The path is $(brew_prefix)/bin/bash, never `command -v bash`: hooks run under whatever bash won
# the PATH race, which in a nested login shell may be /bin/bash itself, so resolving through PATH
# could register the very 3.2 we are escaping and still look like a success. It is also the
# stable path — brew repoints that symlink on every upgrade, so a resolved Cellar path would
# break login the next time bash is bumped.
post_install() {
  [[ "$(os)" == "macos" ]] || return 0
  local prefix
  prefix=$(brew_prefix)
  [[ -n "$prefix" && -x "$prefix/bin/bash" ]] || return 0
  ppm_login_shell bash "$prefix/bin/bash"
}

# Each rc of the home's that is not there: its newest backup put back (the highest .pre-anfs.<n>,
# else .pre-anfs), the older ones left
_bash_restore() {
  local f newest
  for f in .bashrc .bash_profile .bash_login; do
    [[ ! -e "$HOME/$f" && ! -L "$HOME/$f" ]] || continue
    newest=$(_bash_backups "$f" | tail -n 1)
    [[ -n "$newest" ]] || continue
    mv "$newest" "$HOME/$f"
    user_message "Restored your $f (from $(basename "$newest"))"
  done
}

# Put back the most recent backup (the highest .pre-anfs.<n>, else .pre-anfs) if this package's link
# is gone, so removing anfs/bash leaves a working shell on a machine whose distro rc we moved aside;
# the older backups stay where they are.
#
# The login shell is deliberately left as it is. ppm remove does not uninstall brew's bash
# (package.yml declares no brew: [bash] — install.sh owns it as an untracked bootstrap formula),
# so the shell keeps working and there is nothing to rescue; changing someone's login shell
# during a remove would be a bigger surprise than leaving it. The /etc/shells line stays for the
# same reason plus two more: it is machine-wide, and it is still accurate. Just say what to run.
post_remove() {
  _bash_restore

  [[ "$(os)" == "macos" ]] || return 0
  local prefix current
  prefix=$(brew_prefix)
  [[ -n "$prefix" ]] || return 0
  current=$(dscl . -read "/Users/$(id -un)" UserShell 2>/dev/null | awk '{print $2}') || current=""
  [[ "$current" == "$prefix/bin/bash" ]] || return 0
  user_message "Your login shell is still $current. Removing this package does not uninstall it, so it keeps working.\nTo switch back: chsh -s /bin/zsh"
}
