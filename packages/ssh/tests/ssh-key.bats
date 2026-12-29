#!/usr/bin/env bats
# ssh-key — offline: a temp HOME, ssh-keygen real, ssh-add a stub whose keys are the lines of
# $AGENT (none: it fails, as the real one does with an empty agent).
#
#   bats packages/ssh/tests/ssh-key.bats

unset ANFS_JOB _ANFS_JOB_SAID  # a person's ANFS_JOB never reaches a test (lib/anfs/job.sh)

bats_require_minimum_version 1.5.0

# a check that something did not happen (a bare `! cmd` counts only as the last line)
not() { ! "$@"; }

setup() {
  SSH_KEY="$BATS_TEST_DIRNAME/../home/.local/bin/ssh-key"
  local lib="${ANFS_TEST_LIB:-${ANFS_LIB:-$(a=$(command -v anfs) && a=$(readlink -f "$a") && echo "${a%/*/*}/lib/anfs")}}"
  [[ -f "$lib/bash.sh" && -f "$lib/table.sh" ]] || skip "anfs's libraries are not installed at $lib"
  mkdir -p "$BATS_TEST_TMPDIR/home/.local/lib" "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/keys"
  ln -s "$(cd "$lib" && pwd -P)" "$BATS_TEST_TMPDIR/home/.local/lib/anfs"
  export ANFS_LIB="$(cd -P "$BATS_TEST_TMPDIR/home/.local/lib/anfs" && pwd)"
  HOME=$(cd "$BATS_TEST_TMPDIR/home" && pwd -P)
  unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME SSH_AUTH_SOCK ANFS_JSON ANFS_DEBUG
  export HOME ANFS_LOG=off _ANFS_TABLE=tsv
  export AGENT="$BATS_TEST_TMPDIR/agent"
  : > "$AGENT"
  cat > "$BATS_TEST_TMPDIR/bin/ssh-add" <<'EOF'
#!/usr/bin/env bash
[ "$1" = -L ] || exit 2
[ -s "$AGENT" ] || { echo "The agent has no identities."; exit 1; }
cat "$AGENT"
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/ssh-add"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  cd "$HOME"
}

# A key made elsewhere (the laptop the agent was forwarded from)
elsewhere() {
  ssh-keygen -q -t ed25519 -N "" -C "$1" -f "$BATS_TEST_TMPDIR/keys/$1" >/dev/null
  cat "$BATS_TEST_TMPDIR/keys/$1.pub"
}

fp() { ssh-keygen -lf "$1" | awk '{print $2}'; }

@test "list: no keys, nothing listed" {
  run "$SSH_KEY" list
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  _ANFS_TABLE= run "$SSH_KEY" list --json
  [ "$output" = "[]" ]
}

@test "create makes ~/.ssh/id_ed25519 with no passphrase without a terminal; again does nothing" {
  run "$SSH_KEY" create </dev/null
  [ "$status" -eq 0 ]
  [ -f "$HOME/.ssh/id_ed25519" ] && [ -f "$HOME/.ssh/id_ed25519.pub" ]
  # the plan's rows, then the run's
  [[ "$output" =~ "~/.ssh"\ +create\ +plan\ +"mode 700: only you read it" ]]
  [[ "$output" =~ "~/.ssh/id_ed25519.pub"\ +create\ +done\ +"$(fp "$HOME/.ssh/id_ed25519.pub"), and ~/.ssh/id_ed25519" ]]
  [[ "${lines[-1]}" == "Made $(fp "$HOME/.ssh/id_ed25519.pub")"* ]]
  [ "$(stat -f %Lp "$HOME/.ssh" 2>/dev/null || stat -c %a "$HOME/.ssh")" = 700 ]
  [[ "$(cat "$HOME/.ssh/id_ed25519.pub")" == *" $(id -un)@$(hostname -s)" ]]
  ssh-keygen -y -P "" -f "$HOME/.ssh/id_ed25519" >/dev/null
  local before
  before=$(cat "$HOME/.ssh/id_ed25519.pub")

  run "$SSH_KEY" create --type rsa </dev/null
  [ "$status" -eq 0 ]
  [[ "${lines[1]}" =~ ^"~/.ssh/id_ed25519.pub"\ +keep\ +done\ +"you have a key already: $(fp "$HOME/.ssh/id_ed25519.pub") (local)"$ ]]
  [[ "${lines[2]}" == "Nothing to do"* ]]
  [ ! -e "$HOME/.ssh/id_rsa" ]
  [ "$(cat "$HOME/.ssh/id_ed25519.pub")" = "$before" ]
}

@test "list shows a local key, and --json has its keys" {
  "$SSH_KEY" create </dev/null >/dev/null
  local f
  f=$(fp "$HOME/.ssh/id_ed25519.pub")
  run "$SSH_KEY" list
  [ "$output" = "$f	local	~/.ssh/id_ed25519.pub" ]
  _ANFS_TABLE= run "$SSH_KEY" ls --json
  [ "$(yq -p json -r '.[0] | keys | join(" ")' <<< "$output")" = "key status file type comment public" ]
  [ "$(yq -p json -r '.[0].type' <<< "$output")" = ed25519 ]
  [ "$(yq -p json -r '.[0].file' <<< "$output")" = "$HOME/.ssh/id_ed25519.pub" ]
  [ "$(yq -p json -r '.[0].public' <<< "$output")" = "$(cat "$HOME/.ssh/id_ed25519.pub")" ]
}

@test "a .pub without its private key is not a key this machine can use" {
  mkdir -p "$HOME/.ssh"
  elsewhere laptop > "$HOME/.ssh/laptop.pub"
  run "$SSH_KEY" list
  [ -z "$output" ]
}

@test "an agent key is listed, once, and create then does nothing" {
  elsewhere laptop > "$AGENT"
  run "$SSH_KEY" list
  [ "$output" = "$(fp "$BATS_TEST_TMPDIR/keys/laptop.pub")	agent	-" ]
  run "$SSH_KEY" create </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" =~ key:SHA256:[^\ ]+\ +keep\ +done\ +"you have a key already: SHA256:"[^\ ]+" (agent)" ]]
  [ ! -e "$HOME/.ssh/id_ed25519" ]

  # A key both on disk and in the agent is one row: local
  mkdir -p "$HOME/.ssh"
  cp "$BATS_TEST_TMPDIR/keys/laptop" "$BATS_TEST_TMPDIR/keys/laptop.pub" "$HOME/.ssh/"
  run "$SSH_KEY" list
  [ "$(wc -l <<< "$output" | tr -d ' ')" = 1 ]
  [[ "$output" == *"	local	~/.ssh/laptop.pub" ]]
}

@test "list takes the list flags: a filter on a column, the columns, --sort" {
  "$SSH_KEY" create </dev/null >/dev/null
  elsewhere laptop > "$AGENT"
  run "$SSH_KEY" list --status=agent --columns=status,type
  [ "$output" = "agent	ed25519" ]
  run "$SSH_KEY" list --file='~/.ssh/*' --columns=file
  [ "$output" = "~/.ssh/id_ed25519.pub" ]
  run "$SSH_KEY" list --sort=-status --columns=status
  [ "$output" = "local
agent" ]
  run "$SSH_KEY" list --bogus=x
  [ "$status" -eq 64 ]
}

@test "show: the public key as written, the only one; with several, the one named; none is an error" {
  run "$SSH_KEY" show
  [ "$status" -eq 1 ]
  [[ "$output" == *"next: ssh-key create"* ]]

  "$SSH_KEY" create </dev/null >/dev/null
  run "$SSH_KEY" show
  [ "$status" -eq 0 ]
  [ "$output" = "$(cat "$HOME/.ssh/id_ed25519.pub")" ]

  local agent
  agent=$(elsewhere laptop)
  echo "$agent" > "$AGENT"
  run "$SSH_KEY" show
  [ "$status" -eq 64 ]
  run "$SSH_KEY" show "$(fp "$BATS_TEST_TMPDIR/keys/laptop.pub")"
  [ "$output" = "$agent" ]
  run "$SSH_KEY" show SHA256:nope
  [ "$status" -eq 1 ]
}

@test "create --type is checked; completion offers the keys; add and public are gone" {
  run "$SSH_KEY" create --type dsa </dev/null
  [ "$status" -eq 64 ]
  "$SSH_KEY" create </dev/null >/dev/null
  run "$SSH_KEY" __complete show ""
  [[ "$output" == "SHA256:"*"local ~/.ssh/id_ed25519.pub"* ]]
  run "$SSH_KEY" add </dev/null
  [ "$status" -eq 64 ]
  run "$SSH_KEY" public </dev/null
  [ "$status" -eq 64 ]
}

@test "create -n: the plan (~/.ssh, the key files, no passphrase), nothing made; with a key, nothing" {
  # ssh-keygen recorded: under -n only its reads (-l) run
  local real calls="$BATS_TEST_TMPDIR/calls"
  real=$(command -v ssh-keygen)
  printf '#!/usr/bin/env bash\necho "ssh-keygen $*" >> %q\nexec %q "$@"\n' "$calls" "$real" > "$BATS_TEST_TMPDIR/bin/ssh-keygen"
  chmod +x "$BATS_TEST_TMPDIR/bin/ssh-keygen"
  : > "$calls"
  local before
  before=$(find "$HOME" | LC_ALL=C sort)
  run "$SSH_KEY" create -n </dev/null
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "${lines[0]}" =~ ^THING\ +CHANGE\ +STATUS\ +DETAIL$ ]]
  [[ "${lines[1]}" =~ ^"~/.ssh"\ +create\ +plan\ +"mode 700: only you read it"$ ]]
  [[ "${lines[2]}" =~ ^"~/.ssh/id_ed25519.pub"\ +create\ +plan\ +"and ~/.ssh/id_ed25519 (ssh-keygen -t ed25519, comment $(id -un)@$(hostname -s); no passphrase" ]]
  [[ "${lines[3]}" == "Would make 2; nothing is changed (-n)"* ]]
  [ "${lines[4]}" = "next: ssh-key create" ]
  [ "$(find "$HOME" | LC_ALL=C sort)" = "$before" ]
  not grep -q -- ' -f ' "$calls"
  run "$SSH_KEY" create --dry-run --type rsa </dev/null
  [[ "$output" =~ "~/.ssh/id_rsa.pub"\ +create\ +plan\ +"and ~/.ssh/id_rsa (ssh-keygen -t rsa" ]]
  [ "$(find "$HOME" | LC_ALL=C sort)" = "$before" ]

  # a key already: the plan says nothing would be made
  elsewhere laptop > "$AGENT"
  run "$SSH_KEY" create -n </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" =~ key:SHA256:[^\ ]+\ +keep\ +plan\ +"you have a key already: " ]]
  [[ "$output" == *"Nothing to do; nothing is changed (-n)"* ]]
  [ ! -e "$HOME/.ssh" ]
}

@test "create in a job's sandbox (the user's own HOME): refused, ~/.ssh untouched; -n and list go on (anfs-dvzsb)" {
  ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$HOME" run "$SSH_KEY" create
  [ "$status" -eq 1 ] && [[ "$output" == *"ssh-key create left alone: this shell is in job sandbox-guard's sandbox"* ]] || { echo "$output"; false; }
  [ ! -e "$HOME/.ssh" ]
  ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$HOME" run "$SSH_KEY" create -n
  [[ "$output" != *"left alone"* ]]
  [ ! -e "$HOME/.ssh/id_ed25519" ]
}
