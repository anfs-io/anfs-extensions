# 00-env/bash-completion.bash — bash-completion, in an interactive shell (anfs/bash)
#
# Before every other band: generated completion scripts (cobra-style, e.g. varlock's, in 20-tools)
# call its _get_comp_words_by_ref, and anfs/oh-my-bash (10-lib) looks for what it completes
# already. A snippet, not .bashrc's: a package-root machine reads none of this package's rc files
# (anfs-6pqzc). A distro's own ~/.bashrc may have loaded it: both profile.d scripts return early
# when it is (BASH_COMPLETION_VERSINFO), which keeps a reload cheap too. brew's copy also loads
# $HOMEBREW_PREFIX/etc/bash_completion.d, where formulas put theirs.
case $- in
  *i*)
    for _bc in "${HOMEBREW_PREFIX:-/nonexistent}/etc/profile.d/bash_completion.sh" \
               /etc/profile.d/bash_completion.sh; do
      [ -r "$_bc" ] && { . "$_bc"; break; }
    done
    unset _bc

    # The distro's bash-completion only knows /etc/bash_completion.d, so on Linux load the
    # completions Homebrew formulas install. Once per shell: a reload must not re-source them.
    if [ -z "${_PPM_BREW_COMPLETIONS:-}" ] && [ -n "${HOMEBREW_PREFIX:-}" ] &&
       [ -n "${BASH_COMPLETION_VERSINFO:-}" ] &&
       [ ! -r "$HOMEBREW_PREFIX/etc/profile.d/bash_completion.sh" ]; then
      _PPM_BREW_COMPLETIONS=1
      for _bc in "$HOMEBREW_PREFIX"/etc/bash_completion.d/*; do
        [ -r "$_bc" ] && . "$_bc"
      done
      unset _bc
    fi
    ;;
esac
