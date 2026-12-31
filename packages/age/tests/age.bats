#!/usr/bin/env bats
# anfs/age: age and age-keygen from mise, its toml the one mise reads. Offline: nothing is installed.
#
#   bats packages/age/tests </dev/null

unset ANFS_JOB _ANFS_JOB_SAID  # a person's ANFS_JOB never reaches a test (lib/anfs/job.sh)

setup() { PKG="$BATS_TEST_DIRNAME/.."; }

@test "age.toml: age from mise, latest, under [tools]" {
  run yq -p toml -o yaml -r '.tools.age' "$PKG/home/.config/mise/conf.d/age.toml"
  [ "$status" -eq 0 ]
  [ "$output" = latest ]
}

@test "the toml is not named fnox.toml (fnox reads any fnox.toml as its own)" {
  [ ! -e "$PKG/home/.config/mise/conf.d/fnox.toml" ]
}

@test "package.yml: depends on mise, the package that brings it; layer common" {
  run yq -r '.depends[]' "$PKG/package.yml"
  [ "$status" -eq 0 ]
  [ "$output" = mise ]
  run yq -r '.meta.layer' "$PKG/package.yml"
  [ "$output" = common ]
}
