# surfpool.sh (anfs/surfpool), in either shell

# surfpool writes _surfpool into the current directory instead of printing it: zsh only
if [ "${ANFS_CLI_SHELL:-}" = zsh ] && command -v surfpool >/dev/null 2>&1 &&
   [ -n "${_PPM_FPATH:-}" ] && [ ! -s "$_PPM_FPATH/_surfpool" ]; then
  mkdir -p "$_PPM_FPATH" && (cd "$_PPM_FPATH" && surfpool completions zsh >/dev/null 2>&1)
fi
