#!/usr/bin/env bats
# Every container here that depends on valkey reads its bind output under the name pcm exports,
# ANFS_PCM_VALKEY_<KEY>, and its compose renders with the values (postgres's dependents.bash, the
# one check for both). podman is stubbed: no engine, no valkey.
# Run: bats containers/valkey/tests/dependents.bats </dev/null

bats_require_minimum_version 1.5.0

load ../../postgres/tests/dependents

setup() {
  T=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  mkdir -p "$T/bin"
  cat > "$T/bin/podman" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  ps) echo valkey_valkey_1 ;;
  exec) echo "(integer) 3" ;;
esac
STUB
  chmod +x "$T/bin/podman"
  export PATH="$T/bin:$PATH" VALKEY_DATABASES=16 ANFS_PCM_PROJECT=valkey
  [ "$(command -v podman)" = "$T/bin/podman" ]
}

@test "every dependent of valkey sees its values (glitchtip's VALKEY_URL, gitlab's redis host)" {
  run dependents_of valkey
  [[ " ${lines[*]} " == *" glitchtip "* && " ${lines[*]} " == *" gitlab "* ]] || { echo "$output"; return 1; }
  run check_dependents valkey
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}
