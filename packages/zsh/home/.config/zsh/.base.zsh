# ~/.config/zsh/.base.zsh — anfs's line (anfs/zsh)
#
# Sourced by .zshrc (an interactive shell) and .zprofile (a login shell that is not interactive:
# `zsh -l -c`, pmm exec, an agent's or a script's login shell; anfs-ugcc). Everything the shell
# gets at its start (XDG, ANFS_CLI_SHELL, Homebrew, PATH, ensure_path, then the bands: 00-env in
# every shell, the rest in an interactive one) is core's `anfs shell init zsh` (lib/anfs/shell.sh,
# anfs_shell_start) and the packages' band snippets, this package's included: never this file's,
# so a package-root machine, whose home's ~/.zshrc is the person's with anfs's line in it and
# reads none of this package's rc files, starts the same (anfs-6pqzc). Nothing here prints on
# stdout. Not a band file: core's loader never loads a file at a tier's top.
#
# anfs is found by path when it is not on PATH yet (a login shell's PATH before Homebrew's): the
# home's bin, then the shell's Homebrew (HOMEBREW_PREFIX), else the usual prefixes. When it cannot run, the library is sourced itself (ANFS_LIB,
# else the installed anfs's, <prefix>/lib/anfs beside its bin/anfs), so the shell keeps its
# snippets. No anfs at all: no snippets, said.
# Its locals are prefixed: the snippets load inside this function, and a name of theirs is not
# to meet one of its.
() {
  local _azb_anfs=${commands[anfs]:-} _azb_p _azb_init _azb_lib
  if [[ -z $_azb_anfs ]]; then
    # the shell's Homebrew when it has one (HOMEBREW_PREFIX), else the usual prefixes'
    local -a _azb_dirs=($HOME/.local/bin /opt/homebrew/bin /usr/local/bin /home/linuxbrew/.linuxbrew/bin)
    [[ -z ${HOMEBREW_PREFIX:-} ]] || _azb_dirs=($HOME/.local/bin $HOMEBREW_PREFIX/bin)
    for _azb_p in $_azb_dirs; do
      [[ -x $_azb_p/anfs ]] && { _azb_anfs=$_azb_p/anfs; break; }
    done
  fi
  if [[ -n $_azb_anfs ]] && _azb_init=$($_azb_anfs shell init zsh) && [[ -n $_azb_init ]]; then
    eval "$_azb_init"
  elif _azb_lib=${ANFS_LIB:-${_azb_anfs:+${_azb_anfs:A:h:h}/lib/anfs}} && [[ -n $_azb_lib && -r $_azb_lib/shell.sh ]]; then
    source "$_azb_lib/shell.sh" && anfs_shell_start zsh "${XDG_CONFIG_HOME:-$HOME/.config}"
  else
    print -u2 "~/.config/zsh/.base.zsh: no shell loader (anfs's lib/anfs/shell.sh): no snippets loaded; install anfs (brew install anfs-io/tap/anfs-agents)"
  fi
}
