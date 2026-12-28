#!/usr/bin/env bash
# ruby's postinstall (ruby.toml): what every ruby mise installs gets, in place of mise's deprecated
# default gems file (ruby.default_packages_file, gone in mise 2027.11.0). mise runs it with
# MISE_TOOL_INSTALL_PATH, the new ruby's directory.
#   1. the default gems: ~/.local/share/ruby/default-gems, which packages add to (anfs/ruby's
#      install_gem), installed with the new ruby's own gem
#   2. ruby-lsp for nvim's Mason (ruby-lsp.sh)
set -uo pipefail
# The bash floor first (core AGENTS.md, "The bash floor"): mise starts this with the PATH it has,
# which may find macOS's 3.2. The library as every tool finds it: ANFS_LIB, else the anfs on PATH's
_anfs_lib=${ANFS_LIB:-}
if [ -z "$_anfs_lib" ] && _anfs_lib=$(command -v anfs); then
  while [ ! -f "${_anfs_lib%/*/*}/lib/anfs/paths.sh" ] && [ -L "$_anfs_lib" ]; do
    _anfs_l=$(readlink "$_anfs_lib"); case $_anfs_l in /*) _anfs_lib=$_anfs_l ;; *) _anfs_lib=${_anfs_lib%/*}/$_anfs_l ;; esac
  done
  _anfs_lib=${_anfs_lib%/*/*}/lib/anfs
fi
[ -f "$_anfs_lib/bash.sh" ] || { echo "ruby-postinstall: no anfs library (lib/anfs/bash.sh): install anfs/core" >&2; exit 1; }
# shellcheck source=/dev/null
source "$_anfs_lib/bash.sh"
list="${XDG_DATA_HOME:-$HOME/.local/share}/ruby/default-gems"
gem="${MISE_TOOL_INSTALL_PATH:+$MISE_TOOL_INSTALL_PATH/bin/}gem"
if [[ -s "$list" ]]; then
  mapfile -t gems < <(grep -v -e '^#' -e '^$' "$list")
  if (( ${#gems[@]} )); then
    echo "Installing the default gems into ruby: ${gems[*]}"
    "$gem" install --conservative --no-document "${gems[@]}" || echo "ruby-postinstall: some default gems failed to install" >&2
  fi
fi
"$(dirname -- "${BASH_SOURCE[0]}")/ruby-lsp.sh"
