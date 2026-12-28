#!/usr/bin/env bats
# anfs/ruby's migrate step (ppm.d/ruby/migrate; core's anfs migrate, anfs-384f5): gem-local's repos
# in its config and its gems' links follow the moved directories. A temp HOME; core's libraries the
# kernel checkout beside this one.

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

STEP="$BATS_TEST_DIRNAME/../home/.local/lib/ppm.d/ruby/migrate"
# gem-local's own settings: never the person's (ruby.sh exports them)
unset RUBY_LOCAL_GEMS_HOME RUBY_LOCAL_GEMS_CONFIG

@test "-n says it and changes nothing; the run rewrites the config (~/ kept) and relinks the gems; again nothing" {
  mkdir -p "$XDG_CONFIG_HOME/ruby" "$XDG_DATA_HOME/gems" "$HOME/other/gem"
  printf '%s\n' "~/.local/share/anfs/spaces/acme/technical/sdk" "# a comment" "$HOME/other" > "$XDG_CONFIG_HOME/ruby/local-gems"
  ln -s "$OLD/technical/sdk" "$XDG_DATA_HOME/gems/acme-sdk"
  ln -s "$HOME/other/gem" "$XDG_DATA_HOME/gems/other"
  run "$STEP" -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"local-gems"*"rewrite"*"1 repo"* ]] || { echo "$output"; false; }
  [[ "$output" == *"relink"*"1 gem link"* ]] || { echo "$output"; false; }
  [ "$(readlink "$XDG_DATA_HOME/gems/acme-sdk")" = "$OLD/technical/sdk" ]
  grep -qx '~/.local/share/anfs/spaces/acme/technical/sdk' "$XDG_CONFIG_HOME/ruby/local-gems"
  moved
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$XDG_CONFIG_HOME/ruby/local-gems")" = "~/.local/share/anfs/organizations/acme/spaces/technical/sdk" ]
  [ "$(sed -n 2p "$XDG_CONFIG_HOME/ruby/local-gems")" = "# a comment" ]
  [ "$(sed -n 3p "$XDG_CONFIG_HOME/ruby/local-gems")" = "$HOME/other" ]
  [ "$(readlink "$XDG_DATA_HOME/gems/acme-sdk")" = "$NEW/technical/sdk" ]
  [ -d "$XDG_DATA_HOME/gems/acme-sdk/" ]
  [ "$(readlink "$XDG_DATA_HOME/gems/other")" = "$HOME/other/gem" ]
  run "$STEP" </dev/null
  [ "$status" -eq 0 ] && [ -z "$output" ]
  run "$STEP" --check </dev/null
  [ "$status" -eq 0 ]
}
