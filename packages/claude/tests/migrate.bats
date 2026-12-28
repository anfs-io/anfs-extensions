#!/usr/bin/env bats
# anfs/claude's migrate step (agm.d/claude/migrate; core's anfs migrate, anfs-384f5): Claude Code's
# projects folders, .claude.json's keys and the prompts' history follow the moved directories.
# A temp HOME with every XDG directory inside; core's libraries the kernel checkout beside this one;
# fake ps and lsof first on PATH. Nothing of the real ~/.claude is read or written.

setup() {
  local beside="$BATS_TEST_DIRNAME/../../../../kernel/distro/lib/anfs"
  LIB="${ANFS_TEST_LIB:-$beside}"
  [[ -f "$LIB/migrate.sh" ]] || skip "no core library with migrate.sh at $LIB"
  LIB=$(cd -P "$LIB" && pwd -P)
  STEP="$BATS_TEST_DIRNAME/../home/.local/lib/agm.d/claude/migrate"
  T=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_DATA_HOME="$T/home/.local/share"
  export XDG_STATE_HOME="$T/home/.local/state" XDG_CACHE_HOME="$T/home/.cache" ANFS_LIB="$LIB"
  unset ANFS_DATA_HOME ANFS_CONFIG_HOME ANFS_STATE_HOME ANFS_CACHE_HOME ANFS_JOB CLAUDE_CONFIG_DIR _ANFS_MIGRATE_DRY
  # the harnesses' and tools' own places: never the person's
  unset PI_CODING_AGENT_DIR MISE_STATE_DIR OPENCODE_DB CLAUDE_CONFIG_DIR RUBY_LOCAL_GEMS_HOME RUBY_LOCAL_GEMS_CONFIG
  export ANFS_LOG=off ANFS_EVENT_LOG=off _ANFS_MACHINE_DEFAULT=
  mkdir -p "$HOME/.claude/projects" "$T/bin"
  D="$XDG_DATA_HOME/anfs"
  OLD="$D/spaces/acme" NEW="$D/organizations/acme/spaces"
  mkdir -p "$OLD/technical" "$NEW"
  # fake ps and lsof (first on PATH; checked below that they are the ones found)
  cat > "$T/bin/ps" <<EOF
#!/bin/sh
cat "$T/ps.out" 2>/dev/null
EOF
  cat > "$T/bin/lsof" <<EOF
#!/bin/sh
# lsof -a -p <pid> -d cwd -Fn
cat "$T/lsof.\$3" 2>/dev/null
EOF
  chmod +x "$T/bin/ps" "$T/bin/lsof"
  export PATH="$T/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
  [ "$(command -v ps)" = "$T/bin/ps" ] && [ "$(command -v lsof)" = "$T/bin/lsof" ]
  MAP="$T/map.tsv"
  printf '%s\t%s\n' "$OLD" "$NEW" > "$MAP"
  export _ANFS_MIGRATE_MAP="$MAP"
}

key() { printf '%s' "${1//[^A-Za-z0-9]/-}"; }

# A projects folder for <dir>: a session whose cwd is <dir> (and a later line elsewhere), a memory
project() {
  local k; k=$(key "$1")
  mkdir -p "$HOME/.claude/projects/$k/memory"
  printf '{"type":"user","cwd":"%s","sessionId":"s1"}\n{"type":"user","cwd":"%s/sub","sessionId":"s1"}\n' "$1" "$1" \
    > "$HOME/.claude/projects/$k/s1.jsonl"
  echo "${2:-memory}" > "$HOME/.claude/projects/$k/memory/MEMORY.md"
}

claude_json() {
  jq -n --arg a "$OLD/technical" --arg b "$HOME/elsewhere" \
    '{numStartups: 3, projects: {($a): {hasTrustDialogAccepted: true}, ($b): {x: 1}},
      githubRepoPaths: {"acme/technical": [$a + "/docs"]}}' > "$HOME/.claude.json"
  chmod 600 "$HOME/.claude.json"
}

@test "the key is Claude Code's: every character but a letter or digit as -" {
  [ "$(key /Users/robertroach/.local/share/anfs/spaces/anfs/technical)" = "-Users-robertroach--local-share-anfs-spaces-anfs-technical" ]
}

@test "-n says each rename and rewrite and changes nothing; the run moves them; a second run does nothing" {
  project "$OLD/technical"
  project "$HOME/elsewhere"
  claude_json
  printf '{"display":"hi","project":"%s","sessionId":"s1"}\n{"display":"x","project":"%s"}\n' "$OLD/technical" "$HOME/elsewhere" \
    > "$HOME/.claude/history.jsonl"
  local ok nk ek
  ok=$(key "$OLD/technical") nk=$(key "$NEW/technical") ek=$(key "$HOME/elsewhere")
  run "$STEP" -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"projects/$ok"*"rename"*"projects/$nk"* ]] || { echo "$output"; false; }
  [[ "$output" == *".claude.json"*"rewrite"* ]]
  [[ "$output" == *"history.jsonl"*"rewrite"* ]]
  [ -d "$HOME/.claude/projects/$ok" ] && [ ! -e "$HOME/.claude/projects/$nk" ]
  jq -e --arg a "$OLD/technical" '.projects | has($a)' "$HOME/.claude.json"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude/projects/$ok" ]
  [ "$(cat "$HOME/.claude/projects/$nk/memory/MEMORY.md")" = memory ]
  [ -d "$HOME/.claude/projects/$ek" ]
  jq -e --arg n "$NEW/technical" --arg e "$HOME/elsewhere" \
    '(.projects | has($n) and has($e) and (keys | length == 2)) and .numStartups == 3
     and .githubRepoPaths["acme/technical"][0] == ($n + "/docs")' "$HOME/.claude.json"
  [ "$(stat -f %Lp "$HOME/.claude.json" 2>/dev/null || stat -c %a "$HOME/.claude.json")" = 600 ]
  [ "$(jq -r -s '.[0].project' "$HOME/.claude/history.jsonl")" = "$NEW/technical" ]
  [ "$(jq -r -s '.[1].project' "$HOME/.claude/history.jsonl")" = "$HOME/elsewhere" ]
  # again: nothing
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  # no map (nothing moved): nothing
  _ANFS_MIGRATE_MAP="$T/none" run "$STEP" </dev/null
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "a folder whose sessions name no directory with its key is left; the name is never guessed" {
  local k; k=$(key "$OLD/technical")
  mkdir -p "$HOME/.claude/projects/$k"
  printf '{"cwd":"%s"}\n' "$HOME/somewhere" > "$HOME/.claude/projects/$k/s.jsonl"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ -d "$HOME/.claude/projects/$k" ]
}

@test "sessions started through a link (another spelling of the cwd): the folder's directory found on disk under the moved place" {
  local k; k=$(key "$OLD/technical/sub-dir")
  mkdir -p "$HOME/.claude/projects/$k" "$NEW/technical/sub-dir"
  printf '{"cwd":"%s"}\n' "$HOME/spaces/technical" > "$HOME/.claude/projects/$k/s.jsonl"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.claude/projects/$k" ]
  [ -f "$HOME/.claude/projects/$(key "$NEW/technical/sub-dir")/s.jsonl" ]
}

@test "into a folder there already: merged, what both have kept beside, said; .claude.json's key there keeps its entry" {
  project "$OLD/technical" old-memory
  project "$NEW/technical" new-memory
  jq -n --arg a "$OLD/technical" --arg n "$NEW/technical" '{projects: {($a): {from: "old"}, ($n): {from: "new"}}}' > "$HOME/.claude.json"
  local ok nk
  ok=$(key "$OLD/technical") nk=$(key "$NEW/technical")
  echo extra > "$HOME/.claude/projects/$ok/s2.jsonl"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"kept"*"MEMORY.md.from-$ok"* ]] || { echo "$output"; false; }
  [[ "$output" == *"merged"* ]]
  [ ! -e "$HOME/.claude/projects/$ok" ]
  [ "$(cat "$HOME/.claude/projects/$nk/memory/MEMORY.md")" = new-memory ]
  [ "$(cat "$HOME/.claude/projects/$nk/memory/MEMORY.md.from-$ok")" = old-memory ]
  [ -f "$HOME/.claude/projects/$nk/s2.jsonl" ]
  [ -f "$HOME/.claude/projects/$nk/s1.jsonl.from-$ok" ]
  jq -e --arg n "$NEW/technical" '(.projects | keys | length == 1) and .projects[$n].from == "new"' "$HOME/.claude.json"
  [[ "$output" == *".claude.json"*"kept"* ]]
}

@test "--check: 75 while a Claude Code session runs in an old place, each said; 0 otherwise" {
  unset _ANFS_MIGRATE_MAP
  printf '  101 /usr/local/bin/claude\n  102 claude\n  103 bash\n' > "$T/ps.out"
  printf 'p101\nfcwd\nn%s\n' "$OLD/technical" > "$T/lsof.101"
  printf 'p102\nfcwd\nn%s\n' "$HOME" > "$T/lsof.102"
  printf 'p103\nfcwd\nn%s\n' "$OLD" > "$T/lsof.103"
  run "$STEP" --check </dev/null
  [ "$status" -eq 75 ]
  [[ "$output" == *"stop: the Claude Code session 101 in ~/.local/share/anfs/spaces/acme/technical (close it)"* ]] || { echo "$output"; false; }
  [[ "$output" != *" 102 "* && "$output" != *" 103 "* ]]
  rm "$T/lsof.101"
  run "$STEP" --check </dev/null
  [ "$status" -eq 0 ]
  # nothing at the old places (migrated): nothing to stop
  printf 'p101\nfcwd\nn%s\n' "$OLD/technical" > "$T/lsof.101"
  rm -rf "$D/spaces"
  run "$STEP" --check </dev/null
  [ "$status" -eq 0 ]
}

@test "CLAUDE_CONFIG_DIR: its projects and its .claude.json" {
  export CLAUDE_CONFIG_DIR="$T/cc"
  mkdir -p "$T/cc/projects"
  local k; k=$(key "$OLD/technical")
  mkdir -p "$T/cc/projects/$k"
  printf '{"cwd":"%s"}\n' "$OLD/technical" > "$T/cc/projects/$k/s.jsonl"
  jq -n --arg a "$OLD/technical" '{projects: {($a): {}}}' > "$T/cc/.claude.json"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ -d "$T/cc/projects/$(key "$NEW/technical")" ]
  jq -e --arg n "$NEW/technical" '.projects | has($n)' "$T/cc/.claude.json"
}

# The move done (what the steps before claude's do in a run): the old place's technical at the new
lift() { mv "$OLD/technical" "$NEW/technical"; }

@test "a folder that is a link, its own folder's directory gone: that folder renamed to the link's new key, the link dropped" {
  local lk tk nk
  lk=$(key "$OLD/technical") tk=$(key "$HOME/spaces/dev") nk=$(key "$NEW/technical")
  mkdir -p "$HOME/.claude/projects/$tk/memory"
  printf '{"cwd":"%s"}\n' "$HOME/spaces/dev" > "$HOME/.claude/projects/$tk/s.jsonl"
  echo dev-memory > "$HOME/.claude/projects/$tk/memory/MEMORY.md"
  ln -s -- "$tk" "$HOME/.claude/projects/$lk"
  run "$STEP" -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"projects/$lk"*"rename"*"a link: projects/$tk"*"-> projects/$nk"*"the link dropped"* ]] || { echo "$output"; false; }
  [ -L "$HOME/.claude/projects/$lk" ] && [ -d "$HOME/.claude/projects/$tk" ] && [ ! -e "$HOME/.claude/projects/$nk" ]
  lift
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"renamed"*"the link dropped"* ]] || { echo "$output"; false; }
  [ ! -e "$HOME/.claude/projects/$lk" ] && [ ! -L "$HOME/.claude/projects/$lk" ] && [ ! -e "$HOME/.claude/projects/$tk" ]
  [ -d "$HOME/.claude/projects/$nk" ] && [ ! -L "$HOME/.claude/projects/$nk" ]
  [ "$(cat "$HOME/.claude/projects/$nk/memory/MEMORY.md")" = dev-memory ]
  run "$STEP" </dev/null
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "a link whose new key is there already: the folder it names merged into it, the link dropped" {
  local lk tk nk
  lk=$(key "$OLD/technical") tk=$(key "$HOME/spaces/dev") nk=$(key "$NEW/technical")
  mkdir -p "$HOME/.claude/projects/$tk/memory"
  printf '{"cwd":"%s"}\n' "$OLD/technical" > "$HOME/.claude/projects/$tk/a.jsonl"
  echo dev-memory > "$HOME/.claude/projects/$tk/memory/MEMORY.md"
  ln -s "$HOME/.claude/projects/$tk" "$HOME/.claude/projects/$lk"
  lift
  project "$NEW/technical" new-memory
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"merged"*"a link: projects/$tk"*"projects/$nk, there already"* ]] || { echo "$output"; false; }
  [ ! -L "$HOME/.claude/projects/$lk" ] && [ ! -e "$HOME/.claude/projects/$tk" ]
  [ -f "$HOME/.claude/projects/$nk/a.jsonl" ] && [ -f "$HOME/.claude/projects/$nk/s1.jsonl" ]
  [ "$(cat "$HOME/.claude/projects/$nk/memory/MEMORY.md")" = new-memory ]
  [ "$(cat "$HOME/.claude/projects/$nk/memory/MEMORY.md.from-$tk")" = dev-memory ]
}

@test "a link to a folder whose own directory is there, or moved: the link renamed, naming that folder (by its new name)" {
  local lk tk nk
  # its own directory there: the folder stays, the link takes the new key
  lk=$(key "$OLD/technical") tk=$(key "$HOME/live") nk=$(key "$NEW/technical")
  mkdir -p "$HOME/live" "$HOME/.claude/projects/$tk"
  printf '{"cwd":"%s"}\n' "$HOME/live" > "$HOME/.claude/projects/$tk/s.jsonl"
  ln -s -- "$tk" "$HOME/.claude/projects/$lk"
  # its own directory moved too: the link names the folder's new name
  local l2 t2 n2 t2n
  mkdir -p "$OLD/other" "$OLD/docs"
  l2=$(key "$OLD/docs") t2=$(key "$OLD/other") n2=$(key "$NEW/docs") t2n=$(key "$NEW/other")
  mkdir -p "$HOME/.claude/projects/$t2"
  printf '{"cwd":"%s"}\n' "$OLD/other" > "$HOME/.claude/projects/$t2/s.jsonl"
  ln -s -- "$t2" "$HOME/.claude/projects/$l2"
  run "$STEP" -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"projects/$lk"*"rename"*"a link -> projects/$nk, naming $tk"* ]] || { echo "$output"; false; }
  [[ "$output" == *"projects/$l2"*"rename"*"a link -> projects/$n2, naming $t2n"* ]] || { echo "$output"; false; }
  [[ "$output" == *"projects/$t2"*"rename"*"-> projects/$t2n"* ]] || { echo "$output"; false; }
  mv "$OLD/technical" "$OLD/other" "$OLD/docs" "$NEW/"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.claude/projects/$lk" ] && [ ! -L "$HOME/.claude/projects/$l2" ]
  [ "$(readlink "$HOME/.claude/projects/$nk")" = "$tk" ] && [ -f "$HOME/.claude/projects/$nk/s.jsonl" ]
  [ "$(readlink "$HOME/.claude/projects/$n2")" = "$t2n" ] && [ -f "$HOME/.claude/projects/$n2/s.jsonl" ]
  [ -d "$HOME/.claude/projects/$t2n" ] && [ ! -e "$HOME/.claude/projects/$t2" ]
  run "$STEP" </dev/null
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "by name: a long session's first lines elsewhere, a directory five deep and one reached by a space's link found" {
  local k1 k2 i
  mkdir -p "$NEW/technical/kernel/packages/core/tests" "$T/src/kernel"
  ln -s "$T/src/kernel" "$NEW/technical/kernel2"
  k1=$(key "$OLD/technical/kernel/packages/core/tests") k2=$(key "$OLD/technical/kernel2")
  mkdir -p "$HOME/.claude/projects/$k1" "$HOME/.claude/projects/$k2"
  for i in $(seq 1 30); do printf '{"cwd":"%s"}\n' "$HOME/elsewhere"; done > "$HOME/.claude/projects/$k1/s.jsonl"
  printf '{"cwd":"%s"}\n' "$OLD/technical/kernel/packages/core/tests" >> "$HOME/.claude/projects/$k1/s.jsonl"
  printf '{"cwd":"%s"}\n' "$T/src/kernel" > "$HOME/.claude/projects/$k2/s.jsonl"
  rmdir "$OLD/technical"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ -f "$HOME/.claude/projects/$(key "$NEW/technical/kernel/packages/core/tests")/s.jsonl" ] || { echo "$output"; false; }
  [ -f "$HOME/.claude/projects/$(key "$NEW/technical/kernel2")/s.jsonl" ] || { echo "$output"; false; }
  [ ! -e "$HOME/.claude/projects/$k1" ] && [ ! -e "$HOME/.claude/projects/$k2" ]
}

@test "by name: a key two moved directories share is no one's: left" {
  mkdir -p "$NEW/a-b" "$NEW/a.b"
  local k; k=$(key "$OLD/a-b")
  mkdir -p "$HOME/.claude/projects/$k"
  printf '{"cwd":"%s"}\n' "$HOME/elsewhere" > "$HOME/.claude/projects/$k/s.jsonl"
  run "$STEP" </dev/null
  [ "$status" -eq 0 ]
  [ -d "$HOME/.claude/projects/$k" ]
}
