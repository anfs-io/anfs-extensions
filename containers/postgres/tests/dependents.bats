#!/usr/bin/env bats
# Every container here that depends on postgres reads its bind output under the name pcm exports,
# ANFS_PCM_POSTGRES_<KEY>, and its compose renders with the values (dependents.bash). podman is
# stubbed: no engine, no postgres; the role's password is the test's own.
# Run: bats containers/postgres/tests/dependents.bats </dev/null

bats_require_minimum_version 1.5.0

load dependents

setup() {
  T=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  mkdir -p "$T/bin" "$T/state"
  cat > "$T/bin/podman" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  ps) echo postgres_postgres_1 ;;
  exec) cat >/dev/null 2>&1 </dev/stdin || true; echo 1 ;;
esac
exit 0
STUB
  chmod +x "$T/bin/podman"
  export PATH="$T/bin:$PATH" POSTGRES_PASSWORD=x POSTGRES_USER=postgres POSTGRES_DB=postgres
  export ANFS_PCM_STATE_HOME="$T/state" ANFS_PCM_PROJECT=postgres
  [ "$(command -v podman)" = "$T/bin/podman" ]
}

@test "every dependent of postgres sees its values (glitchtip's DATABASE_URL, authentik's AUTHENTIK_POSTGRESQL__*)" {
  run dependents_of postgres
  [[ " ${lines[*]} " == *" glitchtip "* && " ${lines[*]} " == *" authentik "* ]] || { echo "$output"; return 1; }
  run check_dependents postgres
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the check catches a dependent on another name" {
  mkdir -p "$T/c/postgres" "$T/c/app"
  cp "$BATS_TEST_DIRNAME/../bind" "$T/c/postgres/bind"
  printf 'x-pcm:\n  depends_on:\n    postgres: {database: app}\nservices:\n  app:\n    environment:\n      DATABASE_URL: ${_PCM_POSTGRES_URL}\n' > "$T/c/app/compose.yml"
  CONTAINERS="$T/c"
  run check_dependents postgres
  [ "$status" -eq 1 ]
  [[ "$output" == *"app: reads a postgres value under a name pcm does not export"* ]]
  printf 'x-pcm:\n  depends_on:\n    postgres: {database: app}\nservices:\n  app:\n    environment:\n      DATABASE_URL: ${ANFS_PCM_POSTGRES_DSN}\n' > "$T/c/app/compose.yml"
  run check_dependents postgres
  [ "$status" -eq 1 ]
  [[ "$output" == *"reads ANFS_PCM_POSTGRES_DSN, which postgres's bind does not print"* ]]
}
