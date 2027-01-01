#!/usr/bin/env bats
# An organisation's secrets (store.sh; sardine anfs-ftkl4 Q1-Q4): this host's age key (vsm key
# create|show), the store in the organisation's .anfs (secrets/secrets.toml, a fnox config of the
# age provider), its readers (vsm secret reader list|add|remove, re-encrypting), and the values
# (vsm secret set|get|exec), with anfs's adapter (anfs.d/vsm/secret). The real fnox (mise's), a
# fake age-keygen making real keys (tests/fake/age-keygen, Ruby's OpenSSL), keys made here per
# test: no real store, key or password manager. A value is never in argv, the output or a log;
# nothing waits on stdin.
# Run: bats packages/vsm/tests/store.bats </dev/null

load helper
bats_require_minimum_version 1.5.0

setup() {
  # the real fnox and a ruby for the fake age-keygen, found before vsm_setup narrows PATH
  FNOX_BIN=$(mise which fnox 2>/dev/null) || FNOX_BIN=$(command -v fnox) || FNOX_BIN=""
  RUBY=$(mise which ruby 2>/dev/null) || RUBY=$(command -v ruby) || RUBY=""
  vsm_setup
  [[ -n "$FNOX_BIN" && -x "$FNOX_BIN" ]] || skip "no fnox"
  [[ -n "$RUBY" ]] || skip "no ruby for the fake age-keygen"
  "$RUBY" -ropenssl -e 'OpenSSL::PKey.generate_key("X25519").raw_private_key' 2>/dev/null || skip "this ruby's OpenSSL has no X25519"
  ln -sf "$RUBY" "$TOOLS/ruby"
  # age-keygen: the fake, in its own directory (a test takes it away)
  AGEDIR="$BATS_TEST_TMPDIR/age"
  mkdir -p "$AGEDIR"
  ln -sf "$VSM_PKG/tests/fake/age-keygen" "$AGEDIR/age-keygen"
  # fnox through a shim that logs its argv (a value must never be there), then the real one
  FNOXDIR="$BATS_TEST_TMPDIR/fnox"
  mkdir -p "$FNOXDIR"
  cat > "$FNOXDIR/fnox" <<EOF
#!/usr/bin/env bash
printf 'fnox %s\n' "\$*" >> "\$STUBLOG"
exec "$FNOX_BIN" "\$@"
EOF
  chmod +x "$FNOXDIR/fnox"
  export PATH="$AGEDIR:$FNOXDIR:$PATH"
  [ "$(command -v fnox)" = "$FNOXDIR/fnox" ]
  [ "$(command -v age-keygen)" = "$AGEDIR/age-keygen" ]
  # anfs: source path <org>/anfs, from the sources directory (69 when it is not there)
  cat > "$STUB/anfs" <<'EOF'
#!/usr/bin/env bash
echo "anfs $*" >> "$STUBLOG"
if [[ "$1 $2" == "source path" ]]; then
  d="$XDG_DATA_HOME/anfs/sources/$3"
  [[ -d "$d" ]] && { echo "$d"; exit 0; }
  echo "anfs: no source '$3'" >&2; exit 69
fi
exit 1
EOF
  chmod +x "$STUB/anfs"
  # rws's .anfs: a git checkout
  ORG="$XDG_DATA_HOME/anfs/sources/rws/anfs"
  mkdir -p "$ORG"
  git -C "$ORG" init -q
  git -C "$ORG" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
  STORE="$ORG/secrets/secrets.toml"
  KEY="$XDG_STATE_HOME/anfs/tools/vsm/age.key"
  export _VSM_HOSTNAME=mac
  VALUE='s3cr3t-value-XYZZY-0123456789'
}

# a second host's key, made here: its file into K2, its public key into P2
other_key() {
  K2="$BATS_TEST_TMPDIR/other.key"
  age-keygen -o "$K2" 2>/dev/null
  P2=$(age-keygen -y "$K2")
}

# vsm as another host: its key in place of this one's for <command...>
as_other() {
  mv "$KEY" "$KEY.mine"
  cp "$K2" "$KEY"
  run "$@"
  rm -f "$KEY"
  mv "$KEY.mine" "$KEY"
}

no_value_anywhere() {
  run grep -rlF -- "$VALUE" "$HOME" "$STUBLOG" "$ORG"
  [ "$status" -eq 1 ]
}

@test "key create: a 0600 file in a 0700 directory, once; show prints the public half only" {
  run "$VSM" key create -n
  [ "$status" -eq 0 ]
  [[ "$output" == *"key mac"* ]]
  [ ! -e "$KEY" ]
  run "$VSM" key create </dev/null
  [ "$status" -eq 0 ]
  [ -f "$KEY" ]
  [ "$(stat -f %Lp "$KEY" 2>/dev/null || stat -c %a "$KEY")" = 600 ]
  [ "$(stat -f %Lp "${KEY%/*}" 2>/dev/null || stat -c %a "${KEY%/*}")" = 700 ]
  [[ "$output" == *"public key age1"* ]]
  [[ "$output" != *AGE-SECRET-KEY* ]]
  run "$VSM" key create </dev/null
  [ "$status" -eq 73 ]
  run "$VSM" key create --if-missing </dev/null
  [ "$status" -eq 0 ]
  run "$VSM" key show
  [ "$status" -eq 0 ]
  [[ "$output" == *"Key: age1"* ]]
  [[ "$output" != *AGE-SECRET-KEY* ]]
  run "$VSM" key show --json
  [ "$(yq -p json -r .key <<< "$output")" = "$(age-keygen -y "$KEY")" ]
}

@test "key: none is 77; no age-keygen to make one is 69" {
  run "$VSM" key show
  [ "$status" -eq 77 ]
  [[ "$output" == *"vsm key create"* ]]
  rm "$AGEDIR/age-keygen"
  run "$VSM" key create
  [ "$status" -eq 69 ]
  [[ "$output" == *"ppm install anfs/age"* ]]
}

@test "secret init: this host's key and rws's store, this host its reader; again, nothing" {
  run "$VSM" secret init rws </dev/null
  [ "$status" -eq 0 ]
  [ -f "$KEY" ] && [ -f "$STORE" ]
  [ "$(stat -f %Lp "$STORE" 2>/dev/null || stat -c %a "$STORE")" = 644 ]
  run yq -p toml -o yaml -r '.providers.readers.type' "$STORE"
  [ "$output" = age ]
  run yq -p toml -o yaml -r '.providers.readers.recipients[]' "$STORE"
  [ "$output" = "$(age-keygen -y "$KEY")" ]
  grep -q '# mac$' "$STORE"
  run "$VSM" secret init rws </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"there already"* ]]
  run "$VSM" reader list rws
  [ "$status" -eq 0 ]
  [[ "$output" == "mac"$'\t'"age1"*$'\t'"yes" ]]
}

@test "set then get: the value from stdin, encrypted in the store; never in argv, output or a file" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  run bash -c 'printf %s "$1" | "$2" secret set rws/push-token' _ "$VALUE" "$VSM"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$VALUE"* ]]
  run yq -p toml -o yaml -r '.secrets.PUSH_TOKEN.provider' "$STORE"
  [ "$output" = readers ]
  no_value_anywhere
  run --separate-stderr "$VSM" secret get rws/push-token </dev/null
  [ "$status" -eq 0 ]
  [ "$output" = "$VALUE" ]
  [ -z "$stderr" ]
  # its name as fnox's: either spelling reads it
  run "$VSM" secret get rws/PUSH_TOKEN </dev/null
  [ "$output" = "$VALUE" ]
  # nothing left beside the store
  [ "$(ls -A "$ORG/secrets")" = secrets.toml ]
  not grep -F -- "$VALUE" "$STUBLOG"
}

@test "set: an empty value, or stdin closed, is refused at once; a bare name is yours (vsm secret create)" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  run timeout 10 "$VSM" secret set rws/empty </dev/null
  [ "$status" -eq 1 ]
  [[ "$output" == *"no value"* ]]
  run "$VSM" secret set mine <<< "x"
  [ "$status" -eq 64 ]
  [[ "$output" == *"vsm secret create"* ]]
  run "$VSM" secret set rws/push-token -n <<< "x"
  [ "$status" -eq 0 ]
  not grep -q PUSH_TOKEN "$STORE"
}

@test "get's exits: 1 not found, 64 a bad name, 69 no store or source or fnox, 77 no key" {
  run "$VSM" secret get 'rws/no such' </dev/null
  [ "$status" -eq 64 ]
  run "$VSM" secret get nosuch/x </dev/null
  [ "$status" -eq 69 ]
  [[ "$output" == *"anfs source pull nosuch/anfs"* ]]
  run "$VSM" secret get rws/x </dev/null
  [ "$status" -eq 69 ]
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  run "$VSM" secret get rws/x </dev/null
  [ "$status" -eq 1 ]
  [[ "$output" == *"no secret rws/x"* ]]
  printf %s "$VALUE" | "$VSM" secret set rws/x >/dev/null 2>&1
  mv "$KEY" "$KEY.away"
  run "$VSM" secret get rws/x </dev/null
  [ "$status" -eq 77 ]
  [[ "$output" == *"vsm key create"* ]]
  mv "$KEY.away" "$KEY"
  rm "$FNOXDIR/fnox"
  run "$VSM" secret get rws/x </dev/null
  [ "$status" -eq 69 ]
  [[ "$output" == *"ppm install anfs/fnox"* ]]
}

@test "a host that is not a reader: 1, naming the command a reader runs" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  printf %s "$VALUE" | "$VSM" secret set rws/x >/dev/null 2>&1
  other_key
  as_other "$VSM" secret get rws/x
  [ "$status" -eq 1 ]
  [[ "$output" == *"not one of rws's readers"* ]]
  [[ "$output" == *"anfs secret reader add rws $P2"* ]]
  [[ "$output" != *"$VALUE"* ]]
}

@test "reader add: another host's key re-encrypts every secret to both; reader remove takes it back" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  printf %s "$VALUE" | "$VSM" secret set rws/x >/dev/null 2>&1
  printf %s other-value-ABCDEFGH | "$VSM" secret set rws/y >/dev/null 2>&1
  other_key
  run "$VSM" reader add rws "$P2" </dev/null
  [ "$status" -eq 64 ]
  [[ "$output" == *"--name"* ]]
  run "$VSM" reader add rws "$P2" --name sapphire -n </dev/null
  [ "$status" -eq 0 ]
  not grep -q sapphire "$STORE"
  run "$VSM" reader add rws "$P2" --name sapphire </dev/null
  [ "$status" -eq 0 ]
  grep -q "\"$P2\", # sapphire" "$STORE"
  as_other "$VSM" secret get rws/x
  [ "$status" -eq 0 ]
  [ "$output" = "$VALUE" ]
  as_other "$VSM" secret get rws/y
  [ "$output" = other-value-ABCDEFGH ]
  run "$VSM" reader list rws
  [ "${#lines[@]}" -eq 2 ]
  [[ "${lines[1]}" == "sapphire"$'\t'"$P2"$'\t'"no" ]]
  # again: there already
  run "$VSM" reader add rws "$P2" --name sapphire </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"already"* ]]
  run "$VSM" reader remove rws sapphire </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"change those 2 secrets"* ]]
  not grep -q "$P2" "$STORE"
  as_other "$VSM" secret get rws/x
  [ "$status" -eq 1 ]
  run "$VSM" secret get rws/x </dev/null
  [ "$output" = "$VALUE" ]
  [ "$(ls -A "$ORG/secrets")" = secrets.toml ]
  no_value_anywhere
}

@test "reader: the last one stays; a host that is not a reader cannot re-encrypt (77)" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  run "$VSM" reader remove rws mac </dev/null
  [ "$status" -eq 1 ]
  [[ "$output" == *"last reader"* ]]
  printf %s "$VALUE" | "$VSM" secret set rws/x >/dev/null 2>&1
  other_key
  cp "$STORE" "$BATS_TEST_TMPDIR/before"
  mv "$KEY" "$KEY.mine"; cp "$K2" "$KEY"
  _VSM_HOSTNAME=sapphire run "$VSM" reader add rws </dev/null
  rm "$KEY"; mv "$KEY.mine" "$KEY"
  [ "$status" -eq 77 ]
  [[ "$output" == *"not one of rws's readers"* ]]
  cmp "$STORE" "$BATS_TEST_TMPDIR/before"
}

@test "reader add on an empty store needs no key of a reader: a new host adds itself" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  other_key
  mv "$KEY" "$KEY.mine"; cp "$K2" "$KEY"
  _VSM_HOSTNAME=sapphire run "$VSM" reader add rws </dev/null
  rm "$KEY"; mv "$KEY.mine" "$KEY"
  [ "$status" -eq 0 ]
  grep -q "\"$P2\", # sapphire" "$STORE"
}

@test "exec: each secret in a variable (its name upper-cased, or VAR=); the exit is the command's" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  printf %s "$VALUE" | "$VSM" secret set rws/push-token >/dev/null 2>&1
  run "$VSM" secret exec rws/push-token T=rws/push-token -- bash -c '[ "$PUSH_TOKEN" = "$T" ] && echo "len ${#T}"; exit 3' </dev/null
  [ "$status" -eq 3 ]
  [ "$output" = "len ${#VALUE}" ]
  run "$VSM" secret exec rws/nope -- bash -c 'echo ran' </dev/null
  [ "$status" -eq 1 ]
  [[ "$output" != *ran* ]]
  not grep -F -- "$VALUE" "$STUBLOG"
}

@test "--commit: the store committed in rws's source, the store's file alone" {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
  run "$VSM" secret init rws --commit </dev/null
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$ORG" status --porcelain)" ]
  run git -C "$ORG" show --name-only --format= HEAD
  [ "$output" = secrets/secrets.toml ]
  run bash -c 'printf %s "$1" | "$2" secret set rws/x --commit' _ "$VALUE" "$VSM"
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$ORG" status --porcelain)" ]
}

# vsm (or the adapter) <args...>: stdout raw into $OUT with each NUL as |, the exit in $status
export_raw() {
  OUT="$BATS_TEST_TMPDIR/out"
  run --separate-stderr bash -c 'o=$1; shift; "$@" > "$o.bin"; rc=$?; tr "\\0" "|" < "$o.bin" > "$o"; rm -f "$o.bin"; exit "$rc"' _ "$OUT" "$@"
}

@test "export: the values rws holds of the names asked, NAME=value and a NUL each, in order; the store read once" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  printf %s "$VALUE" | "$VSM" secret set rws/gh-token >/dev/null 2>&1
  printf '%s\nline two' "$VALUE" | "$VSM" secret set rws/pi__anthropic_api_key >/dev/null 2>&1
  : > "$STUBLOG"
  export_raw "$VSM" secret export rws PI__ANTHROPIC_API_KEY NOPE GH_TOKEN </dev/null
  [ "$status" -eq 0 ]
  [ "$(cat "$OUT")" = "PI__ANTHROPIC_API_KEY=$VALUE
line two|GH_TOKEN=$VALUE|" ]
  [ -z "$stderr" ]
  # one source path; one fnox get per name it holds, never one for a name it does not
  [ "$(grep -c '^anfs source path' "$STUBLOG")" -eq 1 ]
  [ "$(grep -c '^fnox .* get ' "$STUBLOG")" -eq 2 ]
  not grep -q NOPE "$STUBLOG"
  no_value_anywhere
}

@test "export's exits: 1 quietly when none is here (no source, no store, none held, not a reader); 77 no key; 64" {
  export_raw "$VSM" secret export nosuch GH_TOKEN </dev/null
  [ "$status" -eq 1 ]
  [ ! -s "$OUT" ]
  export_raw "$VSM" secret export rws GH_TOKEN </dev/null
  [ "$status" -eq 1 ]
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  printf %s "$VALUE" | "$VSM" secret set rws/gh-token >/dev/null 2>&1
  export_raw "$VSM" secret export rws NOPE OTHER </dev/null
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"none of them in rws's store"* ]]
  # none held: no key needed, nothing decrypted, so a host without one stays quiet
  mv "$KEY" "$KEY.away"
  : > "$STUBLOG"
  export_raw "$VSM" secret export rws NOPE </dev/null
  [ "$status" -eq 1 ]
  not grep -q '^fnox' "$STUBLOG"
  export_raw "$VSM" secret export rws GH_TOKEN </dev/null
  [ "$status" -eq 77 ]
  [[ "$stderr" == *"vsm key create"* ]]
  mv "$KEY.away" "$KEY"
  other_key
  as_other bash -c 'o=$1; shift; "$@" > "$o"' _ "$BATS_TEST_TMPDIR/out" "$VSM" secret export rws GH_TOKEN
  [ "$status" -eq 1 ]
  [[ "$output" == *"not one of rws's readers"* ]]
  [ ! -s "$BATS_TEST_TMPDIR/out" ]
  run "$VSM" secret export rws 'two words' </dev/null
  [ "$status" -eq 64 ]
  run "$VSM" secret export 'Not An Org' GH_TOKEN </dev/null
  [ "$status" -eq 64 ]
  no_value_anywhere
}

@test "export through the adapter: anfs.d/vsm/secret's export word is vsm secret export" {
  ln -s "$VSM" "$STUB/vsm"
  A="$VSM_PKG/home/.local/lib/anfs.d/vsm/secret"
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  printf %s "$VALUE" | "$VSM" secret set rws/gh-token >/dev/null 2>&1
  export_raw "$A" export rws GH_TOKEN NOPE </dev/null
  [ "$status" -eq 0 ]
  [ "$(cat "$OUT")" = "GH_TOKEN=$VALUE|" ]
  export_raw "$A" export rws NOPE </dev/null
  [ "$status" -eq 1 ]
}

@test "the adapter: anfs.d/vsm/secret answers the contract's words through vsm; another word is 64" {
  ln -s "$VSM" "$STUB/vsm"
  A="$VSM_PKG/home/.local/lib/anfs.d/vsm/secret"
  [ -x "$A" ]
  # init (anfs secret setup): this host's key and the organisation's store, then nothing to do
  run "$A" init rws </dev/null
  [ "$status" -eq 0 ]
  [ -f "$ORG/secrets/secrets.toml" ]
  run "$A" init rws </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"there already"* ]]
  run bash -c 'printf %s "$1" | "$2" set rws/x' _ "$VALUE" "$A"
  [ "$status" -eq 0 ]
  run "$A" get rws/x </dev/null
  [ "$status" -eq 0 ]
  [ "$output" = "$VALUE" ]
  run "$A" get rws/none </dev/null
  [ "$status" -eq 1 ]
  run "$A" frobnicate </dev/null
  [ "$status" -eq 64 ]
  rm "$STUB/vsm"
  HOME="$BATS_TEST_TMPDIR/nohome" run "$A" get rws/x </dev/null
  [ "$status" -eq 69 ]
}

@test "your own secret (a bare name): fnox's generated config, 1 when undeclared, 77 when it cannot resolve" {
  # a fake fnox for the person's files: never their password manager
  cat > "$FNOXDIR/fnox" <<'EOF'
#!/usr/bin/env bash
printf 'fnox %s\n' "$*" >> "$STUBLOG"
[ "$FNOX_CONFIG_DIR" = "$XDG_STATE_HOME/fnox" ] || { echo "wrong config" >&2; exit 9; }
for a; do case $a in
  list) printf ' Key  Type\n GH_TOKEN  provider (roteoh)\n LOCKED  provider (roteoh)\n'; exit 0 ;;
  GH_TOKEN) echo gh-own-value-123; exit 0 ;;
esac; done
exit 1
EOF
  chmod +x "$FNOXDIR/fnox"
  run "$VSM" secret get GH_TOKEN </dev/null
  [ "$status" -eq 69 ]
  mkdir -p "$XDG_STATE_HOME/fnox"; : > "$XDG_STATE_HOME/fnox/config.toml"
  run "$VSM" secret get gh-token </dev/null
  [ "$status" -eq 0 ]
  [ "$output" = gh-own-value-123 ]
  grep -q -- "--non-interactive" "$STUBLOG"
  grep -q -- "--timeout 20s" "$STUBLOG"
  run "$VSM" secret get LOCKED </dev/null
  [ "$status" -eq 77 ]
  run "$VSM" secret get NOPE </dev/null
  [ "$status" -eq 1 ]
}

@test "the caller's FNOX_* never reach the store's fnox (no profile, key or config of theirs)" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  printf %s "$VALUE" | "$VSM" secret set rws/x >/dev/null 2>&1
  other_key
  FNOX_AGE_KEY_FILE="$K2" FNOX_PROFILE=elsewhere FNOX_CONFIG_DIR=/nonexistent run "$VSM" secret get rws/x </dev/null
  [ "$status" -eq 0 ]
  [ "$output" = "$VALUE" ]
}

@test "the adapter: reader is vsm reader's (list, add); key list is this host's one row" {
  ln -s "$VSM" "$STUB/vsm"
  A="$VSM_PKG/home/.local/lib/anfs.d/vsm/secret"
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  run "$A" reader list rws </dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == "mac"$'\t'"age1"*$'\t'"yes" ]]
  other_key
  run "$A" reader add rws "$P2" --name sapphire </dev/null
  [ "$status" -eq 0 ]
  run "$VSM" key list
  [ "$status" -eq 0 ]
  [[ "$output" == "$(age-keygen -y "$KEY")"$'\t'"mac"$'\t'"~/.local/state/anfs/tools/vsm/age.key" ]]
}

@test "set's plan names every reader the value goes to; a non-empty fnox-none refuses (69)" {
  "$VSM" secret init rws </dev/null >/dev/null 2>&1
  other_key
  "$VSM" reader add rws "$P2" --name sapphire </dev/null >/dev/null 2>&1
  run "$VSM" secret set rws/x -n <<< "x"
  [ "$status" -eq 0 ]
  [[ "$output" == *"encrypted to 2 readers (mac, sapphire)"* ]]
  mkdir -p "$XDG_STATE_HOME/anfs/tools/vsm/fnox-none"
  printf '[providers.readers]\ntype = "plain"\n' > "$XDG_STATE_HOME/anfs/tools/vsm/fnox-none/config.toml"
  run bash -c 'printf %s "$1" | "$2" secret set rws/x' _ "$VALUE" "$VSM"
  [ "$status" -eq 69 ]
  [[ "$output" == *"fnox-none is not empty"* ]]
  not grep -q '^X *=' "$STORE"
}
