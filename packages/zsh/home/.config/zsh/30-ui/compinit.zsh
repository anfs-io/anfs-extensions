# 30-ui/compinit.zsh — compinit, once per shell, after the tools' snippets (anfs/zsh)
#
# The 20-tools/ files' anfs_complete calls have written their completions into $_PPM_FPATH by now,
# so a tool installed since the last shell completes in this one; a compdef called before this
# was queued (10-lib/completion.zsh: _zsh_compinit makes them), one called after is compinit's
# own. A framework that ran compinit itself (anfs/oh-my-zsh, in 10-lib) is not followed by a
# second: _zsh_compinit only makes the queued compdefs then. A snippet, not .zshrc's: a package
# root's machine reads none of this package's rc files (anfs-6pqzc).

(( $+functions[_zsh_compinit] )) && _zsh_compinit
