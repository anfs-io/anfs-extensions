#!/usr/bin/env bats
# vsm's command line: every file parses, help, --version, usage errors, the config group,
# completion.
# Run: bats packages/vsm/tests </dev/null

load helper

setup() { vsm_setup; }

@test "every shell file of the package parses (bash -n)" {
  local f
  for f in "$VSM" "$VSM_PKG"/home/.local/lib/anfs/tools/vsm/*.sh "$VSM_PKG"/home/.config/sh/20-tools/*.sh \
           "$VSM_PKG"/tests/fake/*.sh "$VSM_PKG"/tests/*.bash "$VSM_PKG"/tests/fake/*.bash; do
    run bash -n "$f"
    [ "$status" -eq 0 ] || { echo "$f: $output"; return 1; }
  done
}

@test "--version is the package's, and help lists the commands" {
  run "$VSM" --version
  [ "$status" -eq 0 ]
  [ "$output" = "vsm $(sed -n 's/^version: *//p' "$VSM_PKG/package.yml")" ]
  run "$VSM" help
  [ "$status" -eq 0 ]
  local c
  for c in setup account vault item secret status config; do
    [[ "$output" == *"  $c"* ]] || { echo "no $c in: $output"; return 1; }
  done
  run "$VSM" vault
  [[ "$output" == *"list, ls"* && "$output" == *"create"* && "$output" == *"apply"* && "$output" == *"import"* && "$output" == *"stamp"* ]]
}

@test "an unknown command or option is a usage error (64)" {
  run "$VSM" bogus
  [ "$status" -eq 64 ]
  run "$VSM" vault create x --bogus
  [ "$status" -eq 64 ]
  [[ "$output" == *"usage: vsm vault create"* ]]
}

@test "vault create without --purpose, or with a wrong one or kind, is a usage error" {
  std_accounts
  run "$VSM" vault create x
  [ "$status" -eq 64 ]
  [[ "$output" == *"--purpose is required"* ]]
  run "$VSM" vault create x --purpose prod
  [ "$status" -eq 64 ]
  run "$VSM" vault create x --purpose dev --kind space
  [ "$status" -eq 64 ]
  [[ "$output" == *"later"* ]]
  run "$VSM" vault stamp
  [ "$status" -eq 64 ]
  run "$VSM" vault stamp x --all
  [ "$status" -eq 64 ]
}

@test "the config group: vsm.env documents every setting vsm reads" {
  ln -s "$VSM_PKG/home/.config/anfs/tools/vsm/vsm.env" "$XDG_CONFIG_HOME/anfs/tools/vsm/vsm.env"
  run "$VSM" config list
  [ "$status" -eq 0 ]
  [[ "$output" == *ANFS_VSM_ACCOUNT* && "$output" == *ANFS_VSM_SOURCE* ]]
  # every ${VSM_X:-...} or ${VSM_X:=...} the code reads has its line
  local name
  for name in $(grep -ohE '\$\{VSM_[A-Z_]+:[-=]' "$VSM" "$VSM_PKG"/home/.local/lib/anfs/tools/vsm/*.sh | sed 's/^\${//; s/:.$//' | sort -u); do
    case $name in ANFS_VSM_*_HOME) continue ;; esac
    grep -q "^#$name=" "$VSM_PKG/home/.config/anfs/tools/vsm/vsm.env" || { echo "$name is not in vsm.env"; return 1; }
  done
}

@test "completion offers accounts, vaults and purposes from the files" {
  std_accounts
  vsm_file vaults.yml <<'EOF'
- name: rj-dev
  account: roteoh
  kind: user
  purpose: dev
EOF
  run "$VSM" __complete vault create x --account ""
  [[ "$output" == *roteoh* && "$output" == *personal* ]]
  run "$VSM" __complete vault apply ""
  [[ "$output" == *rj-dev* ]]
  run "$VSM" __complete vault create x --purpose ""
  [[ "$output" == *dev* && "$output" == *ops* ]]
  # accounts.yml's map form, as yq indents it
  printf 'accounts:\n  - name: mapped\n    type: fake\n    id: M1\n' > "$SRC_FILES/accounts.yml"
  run "$VSM" __complete vault create x --account ""
  [[ "$output" == *mapped* ]]
  run "$VSM" __complete item create x --vault ""
  [[ "$output" == *rj-dev* ]]
}

@test "no jq in vsm: JSON is read with yq (core installs it)" {
  # a call, not a comment that names it
  run bash -c 'grep -rnwE jq "$@" | grep -vE "^[^:]+:[0-9]+:[[:space:]]*#"' _ "$VSM" "$VSM_PKG/home" "$VSM_PKG/tests/fake"
  [ -z "$output" ] || { echo "$output"; return 1; }
}
