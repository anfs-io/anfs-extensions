#!/usr/bin/env bats
# vsm setup: accounts.yml from the backends, the source's package the first time, fnox's providers.
# Answers "at a terminal" are piped in with _ANFS_TEST_TERMINAL=1 (core's convention for -i), and
# -y answers the last confirmation.
# Run: bats packages/vsm/tests </dev/null

load helper

setup() {
  vsm_setup
  two_accounts
}

@test "without a terminal, new accounts need --add (64), naming each one seen" {
  run "$VSM" setup
  [ "$status" -eq 64 ]
  [[ "$output" == *"--add"* && "$output" == *"--default"* ]]
  [[ "$output" == *"roteoh  roteoh.1password.com"* ]]
  [[ "$output" == *"?  my.1password.com"* ]]
  [ ! -e "$SRC/packages/vsm" ]
}

@test "the first time: the source's package, both files, the providers; the install suggested" {
  run "$VSM" setup -y --add roteoh,personal=ACC2PERSONAL --default roteoh
  [ "$status" -eq 0 ]
  row "~/.local/share/anfs/sources/me/anfs/packages/vsm/" create done
  row "account roteoh" create done "$PT, roteoh.1password.com, $(test_remote business)"
  row "account personal" create done "$PT, my.1password.com, $(test_remote individual)"
  commit_said packages/vsm
  grep -q '^version: 0.1.0$' "$SRC/packages/vsm/package.yml"
  grep -q '^description: ' "$SRC/packages/vsm/package.yml"
  [ "$(yq -r '.accounts[] | [.name, .type, .id, .url, .remote, (.default // "-")] | join(" ")' "$SRC_FILES/accounts.yml")" = \
    "roteoh $PT ACC1ROTEOH roteoh.1password.com true true
personal $PT ACC2PERSONAL my.1password.com $(test_remote individual | cut -d' ' -f2) -" ]
  [ "$(yq -r 'length' "$SRC_FILES/vaults.yml")" = 0 ]
  [ -f "$XDG_STATE_HOME/fnox/imports.d/vsm.toml" ]
  # -y runs the install it would suggest, its rows nested in setup's
  row "ppm install me/vsm" run done
  grep -qx 'ppm install --by manual me/vsm --json -y' "$STUBLOG"
  # nothing written to ~/.config: vsm writes the source
  [ ! -e "$XDG_CONFIG_HOME/anfs/tools/vsm/accounts.yml" ]
}

@test "without -y the install is suggested, not run; with -n nothing is written" {
  run "$VSM" setup -n --add roteoh
  [ "$status" -eq 0 ]
  row "account roteoh" create plan
  [[ "${lines[-2]}" == "1 account(s) to add; nothing is changed (-n)"* && "${lines[-1]}" == "next: vsm setup --add roteoh" ]]
  [ ! -e "$SRC/packages/vsm" ]
  [ ! -e "$XDG_STATE_HOME/fnox/imports.d/vsm.toml" ]
  # without a terminal the confirmation needs -y (77)
  run "$VSM" setup --add roteoh
  [ "$status" -eq 77 ]
  [ ! -e "$SRC/packages/vsm" ]
}

@test "the answers at a terminal: add each? its short name, then the default" {
  # roteoh: yes, keep the suggestion; my.1password.com: yes, nothing suggested, a bad name, then
  # personal; the default: roteoh
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<'EOF'
y

y
Bad Name
personal
roteoh
EOF
  [ "$status" -eq 0 ]
  [[ "$output" == *"lower case letters, digits"* ]]
  [ "$(yq -r '.accounts[] | .name + " " + ((.default // false) | tostring)' "$SRC_FILES/accounts.yml")" = "roteoh true
personal false" ]
  # not printed: ppm install ran (-y)
  grep -qx 'ppm install --by manual me/vsm --json -y' "$STUBLOG"
}

@test "at a terminal, an account can be left out; the answers end: nothing done" {
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<'EOF'
n
y
work
EOF
  [ "$status" -eq 0 ]
  [ "$(yq -r '.accounts[].name' "$SRC_FILES/accounts.yml")" = work ]
  # one account: no default asked for
  [ "$(yq -r '.accounts[0].default // "none"' "$SRC_FILES/accounts.yml")" = none ]
  rm -rf "$SRC/packages/vsm"
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<< "y"
  [ "$status" -eq 1 ]
  [[ "$output" == *"nothing done"* ]]
}

@test "run again: the entries are kept, only new accounts are offered" {
  run "$VSM" setup -y --add roteoh
  [ "$status" -eq 0 ]
  vsm_link_files
  printf '# a comment of mine\n' >> "$SRC_FILES/accounts.yml"
  # nothing new to say yes to but personal
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<'EOF'
y
personal
roteoh
EOF
  [ "$status" -eq 0 ]
  [[ "$output" != *"Add roteoh.1password.com"* ]]
  [ "$(yq -r '.accounts[].name' "$SRC_FILES/accounts.yml" | xargs)" = "roteoh personal" ]
  grep -q '# a comment of mine' "$SRC_FILES/accounts.yml"
  [ "$(yq -r '.accounts[] | select(.default) | .name' "$SRC_FILES/accounts.yml")" = roteoh ]
  # not the first time: no install
  [ "$(grep -c 'ppm install' "$STUBLOG")" = 1 ]
  # and once more: nothing new, nothing asked
  run "$VSM" setup
  [ "$status" -eq 0 ]
  [[ "$output" == *"No new accounts"* ]]
  run "$VSM" setup -y --add roteoh
  [[ "$output" == *"roteoh is in accounts.yml already"* ]]
}

@test "--add: a name that matches nothing, and my.1password.com without =, are refused" {
  run "$VSM" setup -y --add nosuch
  [ "$status" -eq 1 ]
  [[ "$output" == *"no new account named nosuch"* ]]
  run "$VSM" setup -y --add my
  [ "$status" -eq 1 ]
  run "$VSM" setup -y --add personal=me@personal.example,roteoh
  [ "$status" -eq 64 ]
  [[ "$output" == *"several accounts and no default"* ]]
  run "$VSM" setup -y --add personal=me@personal.example,roteoh --default nosuch
  [ "$status" -eq 64 ]
  run "$VSM" setup -y --add personal=me@personal.example
  [ "$status" -eq 0 ]
  [ "$(yq -r '.accounts[].id' "$SRC_FILES/accounts.yml")" = ACC2PERSONAL ]
}

@test "the source: the one of machine.yml; several need --source or ANFS_VSM_SOURCE (64, naming them)" {
  printf '[{"source":"me/anfs","layer":"machine","path":"%s"},{"source":"work/anfs","layer":"machine","path":"%s"},{"source":"anfs/extensions","layer":"default","path":"%s"}]\n' \
    "$SRC" "$XDG_DATA_HOME/anfs/sources/work/anfs" "$XDG_DATA_HOME/anfs/sources/anfs/extensions" > "$ANFS_SRC_JSON"
  run "$VSM" setup -y --add roteoh
  [ "$status" -eq 64 ]
  [[ "$output" == *"--source"* && "$output" == *"me/anfs work/anfs"* ]]
  run "$VSM" setup -y --add roteoh --source nosuch
  [ "$status" -eq 1 ]
  [[ "$output" == *"no source nosuch"* ]]
  ANFS_VSM_SOURCE=me run "$VSM" setup -y --add roteoh
  [ "$status" -eq 0 ]
  [ -f "$SRC_FILES/accounts.yml" ]
  # once the files are linked, they say where the source is
  vsm_link_files
  run "$VSM" setup -y --source work
  [ "$status" -eq 64 ]
  [[ "$output" == *"your vsm files are in source me/anfs"* ]]
  printf '[]\n' > "$ANFS_SRC_JSON"
  run "$VSM" setup -y --add personal=ACC2PERSONAL --default roteoh
  [ "$status" -eq 0 ]
  [ "$(yq -r '.accounts[].name' "$SRC_FILES/accounts.yml" | xargs)" = "roteoh personal" ]
}

@test "an account the backend cannot read is not added; a backend that cannot list is warned of" {
  backend_down info
  run "$VSM" setup -y --add roteoh
  [ "$status" -eq 0 ]
  [[ "$output" == *"could not read the account; not added"* ]]
  [ ! -e "$SRC_FILES/accounts.yml" ]
  rm "$VSM_TEST_BACKEND/down-info"
  backend_down accounts
  run "$VSM" setup
  [ "$status" -eq 0 ]
  [[ "$output" == *"could not list its accounts"* ]]
}

@test "a declined account is recorded (ignore:) and not offered again; --all offers it; --add takes it" {
  run "$VSM" setup -y --add roteoh
  [ "$status" -eq 0 ]
  vsm_link_files
  # at a terminal: no to my.1password.com
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<< "n"
  [ "$status" -eq 0 ]
  row "account my.1password.com" update done "declined: not offered again (vsm setup --all)"
  [ "$(yq -r '.ignore | join(" ")' "$SRC_FILES/accounts.yml")" = ACC2PERSONAL ]
  # not asked again; without a terminal no 64 for it
  run "$VSM" setup
  [ "$status" -eq 0 ]
  [[ "$output" == *"Declined before, not offered (vsm setup --all offers them): my.1password.com"* ]]
  [[ "$output" == *"No new accounts"* ]]
  # --all asks again; declined again, the list is as it was
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup --all -y <<< "n"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Add my.1password.com"* ]]
  [ "$(yq -r '.ignore | join(" ")' "$SRC_FILES/accounts.yml")" = ACC2PERSONAL ]
  # --add takes it, and it leaves the list
  run "$VSM" setup -y --add personal=ACC2PERSONAL --default roteoh
  [ "$status" -eq 0 ]
  row "account personal" create done "$PT, my.1password.com, $(test_remote individual), declined before"
  [ "$(yq -r '.accounts[].name' "$SRC_FILES/accounts.yml" | xargs)" = "roteoh personal" ]
  [ "$(yq -r '.ignore // "none"' "$SRC_FILES/accounts.yml")" = none ]
}

@test "accounts.yml's first form, a plain list, is read; the next write makes it the map, comments kept" {
  std_accounts
  yq -i 'del(.[1])' "$SRC_FILES/accounts.yml"
  run "$VSM" account ls
  [ "$status" -eq 0 ]
  [ "$(field roteoh 2)" = "signed in" ]
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<< "n"
  [ "$status" -eq 0 ]
  [ "$(head -1 "$SRC_FILES/accounts.yml")" = "# my accounts" ]
  [ "$(yq -r '.accounts[].name' "$SRC_FILES/accounts.yml")" = roteoh ]
  [ "$(yq -r '.ignore[]' "$SRC_FILES/accounts.yml")" = ACC2PERSONAL ]
  run "$VSM" account ls
  [ "$status" -eq 0 ]
  [ "$(field roteoh 2)" = "signed in" ]
}

@test "the first time, a declined account is not recorded (there is no accounts.yml yet)" {
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<< "n
n"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Not recorded as declined: there is no accounts.yml yet"* ]]
  [ ! -e "$SRC/packages/vsm" ]
}

@test "accounts.yml's ignore: checked on read, with its line" {
  vsm_file accounts.yml <<'EOF'
# mine
accounts:
- name: roteoh
  type: fake
  id: A1
ignore:
- [nested]
colour: blue
EOF
  run "$VSM" account ls
  [ "$status" -eq 1 ]
  [[ "$output" == *"accounts.yml:7: ignore: an account id"* ]]
  [[ "$output" == *"accounts.yml:8: unknown key 'colour'"* ]]
}

@test "a second account, no default yet: the question says what a default is; Enter keeps the account there before" {
  # the person's case (2026-12-15): personal was there, no default; a new account added
  run "$VSM" setup -y --add personal=ACC2PERSONAL
  [ "$status" -eq 0 ]
  vsm_link_files
  [ "$(yq -r '.accounts[0].default // "none"' "$SRC_FILES/accounts.yml")" = none ]
  # -n: asked, the plan shown, nothing written
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -n <<'EOF2'
y


EOF2
  [ "$status" -eq 0 ]
  # the new account's name: what it is for, the names taken, the suggestion
  [[ "$output" == *"  Short name for this new account; taken: personal [roteoh]: "* ]]
  # why the default is asked, then the question: what it means, the choices, the suggestion
  [[ "$output" == *"You have several accounts and none is the default yet."* ]]
  [[ "$output" == *"Default account: the one used when a command names none"$'\n'"  1) personal: $PT, my.1password.com"$'\n'"  2) roteoh: $PT, roteoh.1password.com (new)"* ]]
  row "account personal" update plan "the default: used when a command names none"
  [ "$(yq -r '[.accounts[] | select(.default)] | length' "$SRC_FILES/accounts.yml")" = 0 ]
  # -y takes the first, the account there before, unasked
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<'EOF2'
y

EOF2
  [ "$status" -eq 0 ]
  [ "$(yq -r '.accounts[] | select(.default) | .name' "$SRC_FILES/accounts.yml")" = personal ]
}

@test "the plan shows the default before it asks; -n writes nothing; an existing default is not asked about" {
  run "$VSM" setup -y --add personal=ACC2PERSONAL
  [ "$status" -eq 0 ]
  vsm_link_files
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -n <<'EOF2'
y

roteoh
EOF2
  [ "$status" -eq 0 ]
  row "account roteoh" update plan "the default: used when a command names none"
  [[ "$output" == *"; nothing is changed (-n)"* ]]
  [ "$(yq -r '[.accounts[] | select(.default)] | length' "$SRC_FILES/accounts.yml")" = 0 ]
  # without -y and without a terminal for the confirmation: refused (77), nothing written
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup --default personal --add roteoh
  [ "$status" -eq 77 ]
  row "account personal" update plan "the default"
  [ "$(yq -r '[.accounts[] | select(.default)] | length' "$SRC_FILES/accounts.yml")" = 0 ]
  # a default set: adding another account asks nothing about it and leaves it
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y --default personal <<< "n"
  [ "$status" -eq 0 ]
  backend_account ACC3BW bitwarden.com me@bw.example individual
  _ANFS_TEST_TERMINAL=1 run "$VSM" setup -y <<'EOF2'
y

EOF2
  [ "$status" -eq 0 ]
  [[ "$output" != *"Default account"* && "$output" != *"the default"* ]]
  [ "$(yq -r '.accounts[] | select(.default) | .name' "$SRC_FILES/accounts.yml")" = personal ]
  # --default moves it, and says what it was
  run "$VSM" setup -y --default bitwarden
  [ "$status" -eq 0 ]
  row "account bitwarden" update plan "the default: used when a command names none (was personal)"
}
