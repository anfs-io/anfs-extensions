# ~/.config/zsh/.zshrc — zsh assembled from package snippets (anfs/zsh)
#
# Plain zsh, complete with no framework: completion (compinit, once, after the tools' snippets:
# 30-ui/compinit.zsh), history, options, keys, a prompt and the aliases our files call are anfs/zsh's
# own band snippets. A framework (anfs/oh-my-zsh) is a package that adds a snippet of its own;
# removing it leaves this shell. This file holds only what no snippet can do, in the home's layout
# (a package root's machine never reads it: its ~/.zshrc is the person's, with anfs's line, and
# 00-env/early.zsh runs the early hook there): the early hook, then anfs's line (.base.zsh, which
# .zprofile sources too).

# The early hook: a file a package ships to run first thing in an interactive shell, before any
# snippet can print or read (a content package's powerlevel10k instant prompt, anfs-k0ski). The
# bands are too late for that: any snippet from sh/00-env/ on may print or read. A dotfile, as
# .zshrc: no band. Names no framework. Once: 00-env/early.zsh leaves it when it ran here.
if [[ -r ${ZDOTDIR:-$HOME/.config/zsh}/.early.zsh ]]; then
  typeset -g _zsh_early_ran=1
  source ${ZDOTDIR:-$HOME/.config/zsh}/.early.zsh
fi

# anfs's line (.base.zsh): after the early hook. In an interactive login shell too: .zprofile
# leaves it to this file, so it runs once, after macOS's path_helper (/etc/zprofile). The one
# beside this file's real path (%x:A, through ppm's link): a source updated before its package is
# installed again has it there, never a .zshrc whose .base.zsh is not linked yet.
source "${${(%):-%x}:A:h}/.base.zsh"
