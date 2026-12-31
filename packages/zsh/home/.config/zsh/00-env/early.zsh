# 00-env/early.zsh — the early hook, where .zshrc did not run it (anfs/zsh)
#
# A package-root machine reads none of this package's rc files (anfs-6pqzc): its ~/.zshrc is the
# person's, with anfs's line at its end. The early hook a package ships (zsh/.early.zsh, a content
# package's powerlevel10k instant prompt) runs here then, in an interactive shell, once: as early
# as a snippet can, before the 10-lib band (the frameworks, the slow part). The first root's that
# has one (the roots this load reads: the package root's .config, then ~/.config). In the home's
# layout .zshrc ran it first thing, and this does nothing.

if [[ -o interactive ]] && (( ! ${+_zsh_early_ran} )); then
  () {
    local _aze_root
    for _aze_root in ${(s.:.)ANFS_SHELL_ROOTS:-${XDG_CONFIG_HOME:-$HOME/.config}}; do
      [[ -r $_aze_root/zsh/.early.zsh ]] || continue
      typeset -g _zsh_early_ran=1
      source $_aze_root/zsh/.early.zsh
      break
    done
  }
fi
