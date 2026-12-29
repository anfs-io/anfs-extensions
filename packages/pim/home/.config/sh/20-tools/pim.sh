# pim.sh — pim's shell integration, in either shell: its completion (anfs/core's
# anfs_complete asks `pim __complete`, so nothing here goes stale), and with it `pim cd
# <blueprint>` and `pim target cd <target>` (core's: to where their path says)

anfs_complete pim
