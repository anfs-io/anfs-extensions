#!/usr/bin/env bats
# anfs/pi's migrate step (agm.d/pi/migrate; core's anfs migrate, anfs-384f5): pi's sessions folders,
# by a directory's path, follow the moved directories. A temp HOME.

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

STEP="$BATS_TEST_DIRNAME/../home/.local/lib/agm.d/pi/migrate"
pkey() { local p="${1#/}"; printf -- '--%s--' "${p//\//-}"; }

session() {
  local k; k=$(pkey "$1")
  mkdir -p "$HOME/.pi/agent/sessions/$k"
  printf '{"type":"session","cwd":"%s","id":"%s"}\n{"type":"message"}\n' "$1" "${2:-s1}" > "$HOME/.pi/agent/sessions/$k/${2:-s1}.jsonl"
}

@test "the key is pi's: the path's / as -, between -- and --" {
  [ "$(pkey /Users/robertroach/.local/share/ppm/ai/packages/omlx)" = "--Users-robertroach-.local-share-ppm-ai-packages-omlx--" ]
}

@test "-n says the rename; the run renames, merges into one there already; again nothing" {
  session "$OLD/technical" s1
  session "$HOME/elsewhere" s9
  run "$STEP" -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"rename"*"$(pkey "$NEW/technical")"* ]] || { echo "$output"; false; }
  [ -d "$HOME/.pi/agent/sessions/$(pkey "$OLD/technical")" ]
  session "$NEW/technical" s2
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.pi/agent/sessions/$(pkey "$OLD/technical")" ]
  [ -f "$HOME/.pi/agent/sessions/$(pkey "$NEW/technical")/s1.jsonl" ]
  [ -f "$HOME/.pi/agent/sessions/$(pkey "$NEW/technical")/s2.jsonl" ]
  [ -d "$HOME/.pi/agent/sessions/$(pkey "$HOME/elsewhere")" ]
  run "$STEP" </dev/null
  [ "$status" -eq 0 ] && [ -z "$output" ]
}
