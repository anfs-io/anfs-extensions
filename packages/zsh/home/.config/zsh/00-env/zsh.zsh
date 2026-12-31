# 00-env/zsh.zsh — zsh's patterns, where it finds completions, and pager defaults (anfs/zsh)

# zsh's extended patterns (#, ~ and ^) for the snippets', as they load and as they run: first, in
# the environment band (a snippet, not an rc's line: a package root's machine reads no rc of ours)
setopt extended_glob

# Generated completion files: anfs/core's anfs_complete writes _<cmd> here; core's anfs.zsh reads
# it. Data, not cache, but regenerated on demand: anfs_complete's staleness check rewrites a missing or
# old file, so nothing is ever migrated into it. On fpath here, in 00-env, so that whoever runs
# compinit (30-ui/compinit.zsh's _zsh_compinit, or a framework's snippet in 10-lib) finds it whatever the
# order of the files in a band.
export _PPM_FPATH=${XDG_DATA_HOME:-$HOME/.local/share}/zsh/completions
[[ -d $_PPM_FPATH ]] || mkdir -p $_PPM_FPATH
(( ${fpath[(Ie)$_PPM_FPATH]} )) || fpath=($_PPM_FPATH $fpath)

# A pager for man, git and the like, unless one is set already
if [[ -z $PAGER ]] && (( $+commands[less] )); then
  export PAGER=less
fi
[[ -n $LESS ]] || export LESS=-R
