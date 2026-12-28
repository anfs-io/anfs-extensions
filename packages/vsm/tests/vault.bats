#!/usr/bin/env bats
# account ls, vault ls, vault add, vault create and stamp, against the plugin under test.
# Run: bats packages/vsm/tests </dev/null

load helper

setup() {
  vsm_setup
  two_accounts
  std_accounts
  providers_current
}

@test "account ls: the columns, and --json's keys" {
  run "$VSM" account ls
  [ "$status" -eq 0 ]
  [ "$output" = "roteoh	signed in	$PT	roteoh.1password.com	true	true
personal	signed in	$PT	my.1password.com	false	false" ]
  run env -u _ANFS_TABLE "$VSM" account ls --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.[0] | keys | join(",")' <<< "$output")" = "account,status,type,url,remote,default,id" ]
  [ "$(yq -p json -r '.[1].id' <<< "$output")" = ACC2PERSONAL ]
}

@test "account ls: not signed in, unreachable" {
  # the backend no longer sees personal
  sed -i.bak '/ACC2PERSONAL/d' "$VSM_TEST_BACKEND/accounts.tsv"
  run "$VSM" account ls
  [ "$(field personal 2)" = "not signed in" ]
  backend_down accounts
  run "$VSM" account ls
  [ "$status" -eq 0 ]
  [ "$(field roteoh 2)" = unreachable ]
}

# bats test_tags=vsm:stamp
@test "vault ls: ok, missing, unstamped, unreachable; the columns and --json's keys" {
  backend_vault ACC1ROTEOH rj-dev "anfs: user, dev"
  backend_vault ACC1ROTEOH rj-ops "made by hand"
  vsm_file vaults.yml <<'EOF'
- name: rj-dev
  account: roteoh
  kind: user
  purpose: dev
- name: rj-ops
  account: roteoh
  kind: user
  purpose: ops
- name: rj-new
  account: roteoh
  kind: user
  purpose: dev
EOF
  run "$VSM" vault ls
  [ "$status" -eq 0 ]
  [ "$output" = "rj-dev	ok	roteoh	$PT	user	dev
rj-ops	unstamped	roteoh	$PT	user	ops
rj-new	missing	roteoh	$PT	user	dev" ]
  run env -u _ANFS_TABLE "$VSM" vault ls --json --vault=rj-ops
  [ "$(yq -p json -r '.[0] | keys | join(",")' <<< "$output")" = "vault,status,account,type,kind,purpose,description" ]
  [ "$(yq -p json -r '.[0].description' <<< "$output")" = "made by hand" ]
  backend_down vaults
  run "$VSM" vault ls
  [ "$(field rj-dev 2)" = unreachable ]
}

# bats test_tags=vsm:stamp
@test "vault create: the entry in the source's vaults.yml (comments kept), the vault made with its stamp" {
  run "$VSM" vault create rj-dev --purpose dev -y
  [ "$status" -eq 0 ]
  row "~/.local/share/anfs/sources/me/anfs/packages/vsm/home/.config/anfs/tools/vsm/vaults.yml" update done "declares rj-dev (account roteoh, user, dev)"
  row "vault rj-dev" create done "in roteoh ($PT), stamped 'anfs: user, dev'"
  commit_said packages/vsm
  [ "$(backend_desc ACC1ROTEOH rj-dev)" = "anfs: user, dev" ]
  grep -q '^# my vaults' "$SRC_FILES/vaults.yml"
  [ "$(yq -r '.[] | [.name, .account, .kind, .purpose] | join(" ")' "$SRC_FILES/vaults.yml")" = "rj-dev roteoh user dev" ]
  run "$VSM" vault create rj-ops --purpose ops -y
  [ "$(backend_desc ACC1ROTEOH rj-ops)" = "anfs: user, ops" ]
  run "$VSM" vault ls
  [ "$(field rj-dev 2)" = ok ]
  [ "$(field rj-ops 2)" = ok ]
  # declared twice: 73
  run "$VSM" vault create rj-dev --purpose dev -y
  [ "$status" -eq 73 ]
}

@test "vault create: -n changes nothing; reversible, it asks nothing (anfs-gptfs Q15)" {
  run "$VSM" vault create rj-dev --purpose dev -n
  [ "$status" -eq 0 ]
  row "vault rj-dev" create plan
  [[ "$output" == *"vault rj-dev: to declare; nothing is changed (-n)"* ]]
  [ "$(yq -r 'length' "$SRC_FILES/vaults.yml")" = 0 ]
  not backend_desc ACC1ROTEOH rj-dev
  run "$VSM" vault create rj-dev --purpose dev
  [ "$status" -eq 0 ]
  [ "$(yq -r 'length' "$SRC_FILES/vaults.yml")" = 1 ]
}

# bats test_tags=vsm:stamp
@test "vault create: the rule, an account that cannot have remote identities, and -f" {
  run "$VSM" vault create p-dev --purpose dev --account personal -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"account personal cannot have remote identities"* && "$output" == *"-f"* ]]
  [ "$(yq -r 'length' "$SRC_FILES/vaults.yml")" = 0 ]
  run "$VSM" vault create p-dev --purpose dev --account personal -y -f
  [ "$status" -eq 0 ]
  [ "$(yq -r '.[0].account' "$SRC_FILES/vaults.yml")" = personal ]
  [ "$(backend_desc ACC2PERSONAL p-dev)" = "anfs: user, dev" ]
}

@test "vault create: the account is --account, else ANFS_VSM_ACCOUNT, else the default" {
  yq -i '.[1].remote = true' "$SRC_FILES/accounts.yml"
  ANFS_VSM_ACCOUNT=personal run "$VSM" vault create a --purpose dev -y
  [ "$status" -eq 0 ]
  [ "$(yq -r '.[0].account' "$SRC_FILES/vaults.yml")" = personal ]
  run "$VSM" vault create b --purpose dev -y
  [ "$(yq -r '.[1].account' "$SRC_FILES/vaults.yml")" = roteoh ]
  run "$VSM" vault create c --purpose dev -y --account nosuch
  [ "$status" -eq 1 ]
  [[ "$output" == *"no account nosuch"* ]]
  # no default among several: --account is needed
  yq -i 'del(.[0].default)' "$SRC_FILES/accounts.yml"
  run "$VSM" vault create d --purpose dev -y
  [ "$status" -eq 64 ]
  [[ "$output" == *"which account?"* ]]
}

# bats test_tags=vsm:stamp
@test "vault create: a vault already in the backend is stamped, not made again" {
  backend_vault ACC1ROTEOH rj-dev "made by hand"
  run "$VSM" vault create rj-dev --purpose dev -y
  [ "$status" -eq 0 ]
  row "vault rj-dev" update done "stamped 'anfs: user, dev'"
  [[ "$output" != *"vault rj-dev"*" create "* ]]
  [ "$(backend_desc ACC1ROTEOH rj-dev)" = "anfs: user, dev" ]
}

# bats test_tags=vsm:stamp
@test "vault apply: a declared vault that is missing; nothing to do when it is there; 1 when undeclared" {
  vsm_file vaults.yml <<'EOF'
# mine
- name: rj-ops
  account: roteoh
  kind: user
  purpose: ops
EOF
  run "$VSM" vault apply rj-ops -n
  [ "$status" -eq 0 ]
  row "vault rj-ops" create plan "in roteoh ($PT), stamped 'anfs: user, ops'"
  not backend_desc ACC1ROTEOH rj-ops
  run "$VSM" vault apply rj-ops -y
  [ "$status" -eq 0 ]
  [ "$(backend_desc ACC1ROTEOH rj-ops)" = "anfs: user, ops" ]
  run "$VSM" vault apply rj-ops
  [ "$status" -eq 0 ]
  row "vault rj-ops" keep done "in roteoh, stamped"
  [[ "$output" == *"vault rj-ops: there already"* ]]
  run "$VSM" vault apply nosuch -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"vsm vault create nosuch"* ]]
}

# bats test_tags=vsm:stamp
@test "vault stamp: one vault, or --all; a missing one is refused" {
  backend_vault ACC1ROTEOH rj-dev ""
  backend_vault ACC1ROTEOH rj-ops "old"
  vsm_file vaults.yml <<'EOF'
- name: rj-dev
  account: roteoh
  kind: user
  purpose: dev
- name: rj-ops
  account: roteoh
  kind: user
  purpose: ops
- name: rj-gone
  account: roteoh
  kind: user
  purpose: ops
EOF
  run "$VSM" vault stamp rj-gone -y
  [ "$status" -eq 1 ]
  [[ "$output" == *"vsm vault apply rj-gone"* ]]
  run "$VSM" vault stamp rj-dev -y
  [ "$status" -eq 0 ]
  [ "$(backend_desc ACC1ROTEOH rj-dev)" = "anfs: user, dev" ]
  [ "$(backend_desc ACC1ROTEOH rj-ops)" = old ]
  run "$VSM" vault stamp --all -n
  row "vault rj-ops" update plan "stamped 'anfs: user, ops' (roteoh)"
  [[ "$output" == *"1 vault(s) to stamp; nothing is changed (-n)"* ]]
  [ "$(backend_desc ACC1ROTEOH rj-ops)" = old ]
  run "$VSM" vault stamp --all -y
  [ "$(backend_desc ACC1ROTEOH rj-ops)" = "anfs: user, ops" ]
  run "$VSM" vault stamp --all -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"Every vault is stamped"* ]]
  run "$VSM" vault stamp rj-dev
  [ "$status" -eq 0 ]
  row "vault rj-dev" keep done "stamped already"
}
