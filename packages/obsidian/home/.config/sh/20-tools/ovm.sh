# ovm.sh — ovm's shell integration (anfs/obsidian), in either shell: its completion, and with it
# `ovm cd` (core's: to where `ovm path` says, a document's directory for a document; no argument:
# the vault you are in; outside one it fails, like wsm cd outside a space, and you stay where you
# are).

command -v ovm >/dev/null 2>&1 || return 0

anfs_complete ovm
