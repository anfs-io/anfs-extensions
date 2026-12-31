# ~/.bashrc — bash assembled from package-contributed snippets (anfs/bash)
#
# Two tiers:
#   ~/.config/sh/<band>/*.sh        portable, shared with zsh (most files)
#   ~/.config/bash/<band>/*.bash    only what won't parse in zsh
# loaded band-major by core's shell loader (lib/anfs/shell.sh, through anfs's line below: ADR
# anfs-001, its 2026-12-12 addendum): for each band in order, its sh/ files and then its bash/
# files, the order anfs/zsh loads in. Nothing else in a tier is loaded. Within a band, order must
# not matter: a file never calls, as it loads, a function another file of its band defines.
#
# This file is anfs's line and nothing else. Everything the shell gets at its start is core's
# `anfs shell init bash` (lib/anfs/shell.sh, anfs_shell_start: XDG, ANFS_CLI_SHELL, Homebrew,
# PATH first on every start whatever a login shell's path_helper did, ensure_path, the bands) and
# the packages' band snippets, this package's included (bash/00-env/bash-completion.bash): never
# this file's, so a package-root machine, whose ~/.bashrc is the person's with anfs's line in it
# and reads none of this package's rc files, starts the same (anfs-6pqzc). For every shell that
# reads it: a login shell, interactive or not (.bash_profile sources this file; `su -l u -c cmd`,
# `bash -l -c`, pmm exec and cron's get the 00-env band: anfs-l64j), and ssh's remote command; the
# bands after 00-env in an interactive shell only (the loader's rule). Nothing prints on stdout
# (scp and rsync read it). Under a bash older than 5.2 (macOS's /bin/bash run by hand) the
# environment only, no snippets (anfs_shell_start).
#
# anfs is found by path when it is not on PATH yet (a login shell's PATH before Homebrew's): the
# home's bin, then the shell's Homebrew (HOMEBREW_PREFIX), else the usual prefixes. When it cannot run, the library is sourced itself
# (ANFS_LIB, else the installed anfs's, <prefix>/lib/anfs beside its bin/anfs), so the shell keeps
# its snippets.
_anfs_bin=$(type -P anfs 2>/dev/null) || _anfs_bin=""
if [ -z "$_anfs_bin" ]; then
  # the shell's Homebrew when it has one (HOMEBREW_PREFIX), else the usual prefixes'
  _anfs_init="$HOME/.local/bin:${HOMEBREW_PREFIX:-/opt/homebrew}/bin"
  [ -n "${HOMEBREW_PREFIX:-}" ] || _anfs_init="$_anfs_init:/usr/local/bin:/home/linuxbrew/.linuxbrew/bin"
  while [ -n "$_anfs_init" ]; do
    [ -x "${_anfs_init%%:*}/anfs" ] && { _anfs_bin="${_anfs_init%%:*}/anfs"; break; }
    case "$_anfs_init" in *:*) _anfs_init="${_anfs_init#*:}" ;; *) _anfs_init="" ;; esac
  done
fi
if [ -n "$_anfs_bin" ] && _anfs_init=$("$_anfs_bin" shell init bash) && [ -n "$_anfs_init" ]; then
  eval "$_anfs_init"
elif _anfs_init=${ANFS_LIB:-} && { [ -n "$_anfs_init" ] || { [ -n "$_anfs_bin" ] &&
     _anfs_init=$(readlink -f "$_anfs_bin" 2>/dev/null) && _anfs_init=${_anfs_init%/*/*}/lib/anfs; }; } &&
     [ -r "$_anfs_init/shell.sh" ]; then
  . "$_anfs_init/shell.sh" && anfs_shell_start bash "${XDG_CONFIG_HOME:-$HOME/.config}"
else
  case $- in *i*) echo "~/.bashrc: no shell loader (anfs's lib/anfs/shell.sh): no snippets loaded; install anfs (brew install anfs-io/tap/anfs-agents)" >&2 ;; esac
fi
unset _anfs_init _anfs_bin
