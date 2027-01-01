# claude
#
# Installs Claude Code (mise). It also puts anfs's coordinator hooks and status line into the
# person's ~/.claude/settings.json (agents/06: post_install's settings install merges ours and
# keeps everything else; the adapter is ~/.local/lib/wsm.d/claude/hook), and agm's lifecycle hooks (start
# and before-edit, ~/.local/lib/agm.d/claude/hook: anfs-1msga); its removal takes them out.
# Both run this package's settings, not ~/.local/lib's: post_remove runs after the unstow.
#
# The same writes (anfs-foxoq) turn Remote Control on at every session's start while agm's
# ANFS_AGM_REMOTE is on (anfs setup's "use your agents from your phone?"), and trust anfs's
# folders in ~/.claude.json (the organisations', their jobs', the spaces'). A space wsm installs or
# removes later is trusted or given back through wsm's callbacks (space.installed, space.removed),
# which run the installed writer; agm apply runs it too (the adapter's hooks sync).
# install_check says, for ppm install -n, what post_install would change.

_claude_settings() { "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/home/.local/lib/wsm.d/claude/settings" "$@"; }

# claude itself is declared in .config/mise and installed by ppm

install_check() { _claude_settings __plan 2>/dev/null; }

post_install() {
  _claude_settings install || ppm_fail "anfs/claude could not write its Claude Code hooks (above): fix that, then ppm install anfs/claude" || true
  # the spaces wsm installs and removes later: their folders trusted and given back (the installed
  # writer, the home's or the package root's, never a job's: the place settings.json's hooks keep too)
  ! declare -F anfs_callback_register >/dev/null ||
    anfs_callback_register wsm "$_PPM_CURRENT_PACKAGE" "$(_ANFS_JOB_DIR='' anfs_lib_dir wsm.d/claude)/settings __callback" \
      --on space.installed --on space.removed
}

post_remove() {
  ! declare -F anfs_callback_unregister >/dev/null || anfs_callback_unregister wsm "$_PPM_CURRENT_PACKAGE"
  _claude_settings remove || true
}
