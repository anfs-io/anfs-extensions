#!/usr/bin/env bats
# anfs/mise's migrate step (anfs.d/mise/migrate; core's anfs migrate, anfs-384f5): mise's trust of
# a moved directory made again there. A temp HOME; a fake mise first on PATH, which records.

setup() {
  local beside="$BATS_TEST_DIRNAME/../../../../kernel/distro/lib/anfs"
  LIB="${ANFS_TEST_LIB:-$beside}"
  [[ -f "$LIB/migrate.sh" ]] || skip "no core library with migrate.sh at $LIB"
  LIB=$(cd -P "$LIB" && pwd -P)
  T=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_DATA_HOME="$T/home/.local/share"
  export XDG_STATE_HOME="$T/home/.local/state" XDG_CACHE_HOME="$T/home/.cache" ANFS_LIB="$LIB"
  unset ANFS_DATA_HOME ANFS_CONFIG_HOME ANFS_STATE_HOME ANFS_CACHE_HOME ANFS_JOB _ANFS_MIGRATE_DRY
  # the harnesses' and tools' own places: never the person's
  unset PI_CODING_AGENT_DIR MISE_STATE_DIR OPENCODE_DB CLAUDE_CONFIG_DIR RUBY_LOCAL_GEMS_HOME RUBY_LOCAL_GEMS_CONFIG
  export ANFS_LOG=off ANFS_EVENT_LOG=off _ANFS_MACHINE_DEFAULT=
  mkdir -p "$HOME" "$T/bin"
  export PATH="$T/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
  D="$XDG_DATA_HOME/anfs"
  OLD="$D/spaces/acme" NEW="$D/organizations/acme/spaces"
  mkdir -p "$OLD/technical/sdk" "$NEW"
  MAP="$T/map.tsv"
  printf "%s\t%s\n" "$OLD" "$NEW" > "$MAP"
  export _ANFS_MIGRATE_MAP="$MAP"
}
# the move itself, as the tools step would have made it
moved() { rm -rf "$NEW"; mv "$OLD" "$NEW"; }

STEP="$BATS_TEST_DIRNAME/../home/.local/lib/anfs.d/mise/migrate"

@test "-n says each, changes nothing; the run trusts the new place and takes the old link away; again nothing" {
  printf '#!/bin/sh\necho "$*" >> "%s/mise.calls"\n' "$T" > "$T/bin/mise"; chmod +x "$T/bin/mise"
  [ "$(command -v mise)" = "$T/bin/mise" ]
  local tc="$XDG_STATE_HOME/mise/trusted-configs"
  mkdir -p "$tc" "$HOME/other"
  ln -s "$OLD/technical/sdk" "$tc/technical-sdk-abc"
  ln -s "$HOME/other" "$tc/other-def"
  run "$STEP" -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"organizations/acme/spaces/technical/sdk"*"trust"* ]] || { echo "$output"; false; }
  [ ! -e "$T/mise.calls" ] && [ -L "$tc/technical-sdk-abc" ]
  moved
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  grep -q "trust.*$NEW/technical/sdk" "$T/mise.calls"
  [ ! -L "$tc/technical-sdk-abc" ] && [ -L "$tc/other-def" ]
  [ "$(wc -l < "$T/mise.calls" | tr -d ' ')" = 1 ]
  run "$STEP" </dev/null
  [ "$status" -eq 0 ] && [ -z "$output" ]
}
