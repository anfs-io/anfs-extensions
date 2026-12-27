#!/usr/bin/env bats
# glitchtip's ./mcp-headers (a harness's header helper): a fake pcm first on PATH, nothing of the
# machine's pcm reached. It never starts glitchtip: not running, it fails and binds nothing.
# Run: bats containers/glitchtip/tests/mcp-headers.bats </dev/null

bats_require_minimum_version 1.5.0

DEF="$BATS_TEST_DIRNAME/.."

setup() {
  T=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  mkdir -p "$T/bin"
  cat > "$T/bin/pcm" <<'SH'
#!/usr/bin/env bash
echo "pcm $*" >> "$T/calls"
case "$1" in
  ps) [[ -f "$T/up" ]] && printf 'glitchtip\tUp\tweb\timg\t\tsource/anfs\n'; exit 0 ;;
  bind) echo "API_TOKEN=abc123" ;;
esac
SH
  chmod +x "$T/bin/pcm"
  export T PATH="$T/bin:$PATH"
}

@test "glitchtip not running: fails, said, nothing bound or started" {
  run --separate-stderr "$DEF/mcp-headers" project=p
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"glitchtip is not running"* ]]
  ! grep -q bind "$T/calls"
}

@test "glitchtip running: the bearer header from bind's token" {
  touch "$T/up"
  run --separate-stderr "$DEF/mcp-headers" project=p org=o
  [ "$status" -eq 0 ]
  [ "$output" = '{"Authorization": "Bearer abc123"}' ]
  grep -q "bind glitchtip --as anfs/agents token=read project=p org=o" "$T/calls"
}
