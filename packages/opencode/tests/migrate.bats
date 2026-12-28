#!/usr/bin/env bats
# anfs/opencode's migrate step (agm.d/opencode/migrate; core's anfs migrate, anfs-384f5): its
# database's directories follow the moved directories. A temp HOME, a SQLite database made here,
# a fake ps first on PATH.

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

STEP="$BATS_TEST_DIRNAME/../home/.local/lib/agm.d/opencode/migrate"

db() {
  command -v sqlite3 >/dev/null || skip "no sqlite3"
  DB="$XDG_DATA_HOME/opencode/opencode.db"
  mkdir -p "${DB%/*}"
  sqlite3 "$DB" "CREATE TABLE project (id text PRIMARY KEY, worktree text NOT NULL, name text);
    CREATE TABLE project_directory (project_id text, directory text PRIMARY KEY);
    CREATE TABLE session (id text PRIMARY KEY, directory text, path text, title text);
    INSERT INTO project VALUES ('p1', '$OLD/technical', 'tech'), ('p2', '$HOME/other', 'o');
    INSERT INTO project_directory VALUES ('p1', '$OLD/technical'), ('p1', '$OLD/technical/sdk'), ('p1', '$NEW/technical/sdk');
    INSERT INTO session VALUES ('s1', '$OLD/technical/sdk', 'sub', '$OLD/x'), ('s2', '$OLD-x', 'y', 'z');"
}

@test "-n counts, changes nothing; the run rewrites every directory column, a taken key kept; again nothing" {
  db
  run "$STEP" -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"project.worktree: 1 row"* && "$output" == *"session.directory: 1 row"* ]] || { echo "$output"; false; }
  [ "$(sqlite3 "$DB" "select worktree from project where id='p1'")" = "$OLD/technical" ]
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ "$(sqlite3 "$DB" "select worktree from project where id='p1'")" = "$NEW/technical" ]
  [ "$(sqlite3 "$DB" "select worktree from project where id='p2'")" = "$HOME/other" ]
  [ "$(sqlite3 "$DB" "select directory from session where id='s1'")" = "$NEW/technical/sdk" ]
  [ "$(sqlite3 "$DB" "select directory from session where id='s2'")" = "$OLD-x" ]
  [ "$(sqlite3 "$DB" "select path from session where id='s1'")" = sub ]
  # a column of another name is no directory: left
  [ "$(sqlite3 "$DB" "select title from session where id='s1'")" = "$OLD/x" ]
  [ "$(sqlite3 "$DB" "select count(*) from project_directory where directory = '$OLD/technical/sdk'")" = 1 ]
  [[ "$output" == *"kept"*"project_directory.directory: 1 row"* ]]
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" != *"rewritten"* ]]
}

@test "--check: 75 while opencode runs, said; 0 when not" {
  db
  printf '#!/bin/sh\nprintf "  41 /usr/local/bin/opencode\\n  42 bash\\n"\n' > "$T/bin/ps"; chmod +x "$T/bin/ps"
  [ "$(command -v ps)" = "$T/bin/ps" ]
  run "$STEP" --check </dev/null
  [ "$status" -eq 75 ]
  [[ "$output" == *"stop: opencode 41"* ]]
  printf '#!/bin/sh\nprintf "  42 bash\\n"\n' > "$T/bin/ps"
  run "$STEP" --check </dev/null
  [ "$status" -eq 0 ]
}
