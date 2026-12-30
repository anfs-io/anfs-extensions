#!/usr/bin/env bats
# anfs/gitleaks: gitleaks from mise, its toml the one mise reads. Offline: nothing is installed.
#
#   bats packages/gitleaks/tests </dev/null

unset ANFS_JOB _ANFS_JOB_SAID  # a person's ANFS_JOB never reaches a test (lib/anfs/job.sh)

setup() { PKG="$BATS_TEST_DIRNAME/.."; }

@test "gitleaks.toml: gitleaks from mise, latest" {
  run grep -x 'gitleaks = "latest"' "$PKG/home/.config/mise/conf.d/gitleaks.toml"
  [ "$status" -eq 0 ]
  run grep -x '\[tools\]' "$PKG/home/.config/mise/conf.d/gitleaks.toml"
  [ "$status" -eq 0 ]
}

@test "package.yml: depends on mise, the package that brings it" {
  run yq -r '.depends[]' "$PKG/package.yml"
  [ "$status" -eq 0 ]
  [ "$output" = mise ]
}
