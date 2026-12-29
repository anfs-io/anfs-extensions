#!/usr/bin/env bats
# chrome-devtools-axi's browser (anfs-g00vb): install.sh fetches Chrome for Testing at
# meta.firstmate.chrome with @puppeteer/browsers at meta.firstmate.browsers (an npx stub here),
# writes browser.env, prunes other versions, and fails without one; firstmate.toml's [env] reads
# browser.env, pins chrome-devtools-mcp and sets the idle timeout; doctor reports the browser.
# Run: timeout 120 bats packages/firstmate/tests/browser.bats </dev/null

setup() {
  PKG=$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)
  HOME=$(mkdir -p "$BATS_TEST_TMPDIR/home" && cd "$BATS_TEST_TMPDIR/home" && pwd -P)
  export HOME XDG_DATA_HOME="$HOME/.local/share" XDG_CONFIG_HOME="$HOME/.config"
  unset XDG_STATE_HOME XDG_CACHE_HOME _FM_HOME CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH CHROME_DEVTOOLS_AXI_IDLE_TIMEOUT_MS
  FMH="$XDG_DATA_HOME/anfs/tools/firstmate"
  CHROME=$(yq -r .meta.firstmate.chrome "$PKG/package.yml")
  BROWSERS=$(yq -r .meta.firstmate.browsers "$PKG/package.yml")
  # npx stub: "installs" chrome@<ver> under --path, the way @puppeteer/browsers lays it out, and
  # prints the executable's path (--format '{{path}}'); NPX_FAIL makes it fail
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/npx" <<'SH'
#!/usr/bin/env bash
echo "npx $*" >> "$HOME/npx.log"
[ -n "$NPX_FAIL" ] && { echo "boom" >&2; exit 1; }
while [ $# -gt 0 ]; do
  case $1 in chrome@*) ver=${1#chrome@} ;; --path) path=$2; shift ;; esac; shift
done
exe="$path/chrome/mac_arm-$ver/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"
mkdir -p "${exe%/*}" && printf '#!/bin/sh\n' > "$exe" && chmod +x "$exe"
echo "Downloading..." >&2
echo "$exe"
SH
  chmod +x "$BATS_TEST_TMPDIR/bin/npx"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

hook() {
  bash -c '
    pkg_dir=$1
    user_message() { echo "msg: $*"; }
    ppm_fail() { echo "fail: $*"; return 1; }
    source "$1/install.sh"; "$2"' _ "$PKG" "$1"
}

@test "the pinned Chrome for Testing is fetched with the pinned installer, and browser.env names it" {
  run hook _fm_browser
  [ "$status" -eq 0 ]
  grep -qxF "npx -y @puppeteer/browsers@$BROWSERS install chrome@$CHROME --path $FMH/browsers --format {{path}}" "$HOME/npx.log"
  exe="$FMH/browsers/chrome/mac_arm-$CHROME/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"
  [ "$(cat "$FMH/browser.env")" = "CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH=\"$exe\"" ]
  [[ "$output" == *"msg: chrome-devtools-axi launches Chrome for Testing $CHROME"*"not the installed Google Chrome"* ]]
}

@test "another version already there is pruned; the pinned one is kept" {
  mkdir -p "$FMH/browsers/chrome/mac_arm-150.0.1.2/x" "$FMH/browsers/chrome-headless-shell/mac_arm-150.0.1.2"
  run hook _fm_browser
  [ "$status" -eq 0 ]
  [ ! -e "$FMH/browsers/chrome/mac_arm-150.0.1.2" ]
  [ -d "$FMH/browsers/chrome/mac_arm-$CHROME" ]
  [ -d "$FMH/browsers/chrome-headless-shell/mac_arm-150.0.1.2" ]
}

@test "a failed download fails the install and writes no browser.env" {
  NPX_FAIL=1 run hook _fm_browser
  [[ "$output" == *"fail: firstmate: cannot install Chrome for Testing $CHROME"* ]]
  [ ! -e "$FMH/browser.env" ]
}

@test "firstmate.toml: chrome-devtools-axi has the executable path setting, chrome-devtools-mcp is pinned, an idle timeout is set" {
  toml="$PKG/home/.config/mise/conf.d/firstmate.toml"
  axi=$(yq -p toml -r '.tools."npm:chrome-devtools-axi"' "$toml")
  # CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH arrived after 0.1.39
  [ "$(printf '%s\n' 0.1.40 "$axi" | sort -V | head -n 1)" = 0.1.40 ]
  [[ "$(yq -p toml -r '.tools."npm:chrome-devtools-mcp"' "$toml")" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  [ "$(yq -p toml -r '.env.CHROME_DEVTOOLS_AXI_IDLE_TIMEOUT_MS' "$toml")" -ge 60000 ]
  [[ "$(yq -p toml -r '.env._.file' "$toml")" == *"/anfs/tools/firstmate/browser.env" ]]
}

@test "mise exports browser.env's path and the idle timeout from firstmate.toml" {
  command -v mise >/dev/null || skip "no mise"
  mkdir -p "$XDG_CONFIG_HOME/mise/conf.d" "$FMH"
  cp "$PKG/home/.config/mise/conf.d/firstmate.toml" "$XDG_CONFIG_HOME/mise/conf.d/"
  # only the [env] table: no tool installs in the test
  yq -p toml -o toml -i 'del(.tools)' "$XDG_CONFIG_HOME/mise/conf.d/firstmate.toml"
  printf 'CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH="/a b/Google Chrome for Testing"\n' > "$FMH/browser.env"
  run bash -c 'cd "$HOME" && MISE_DATA_DIR="$HOME/.mise" MISE_CACHE_DIR="$HOME/.mise-cache" mise env -s bash </dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH='/a b/Google Chrome for Testing'"* ]]
  [[ "$output" == *"CHROME_DEVTOOLS_AXI_IDLE_TIMEOUT_MS=900000"* ]]
}

@test "doctor: ok with the browser, FAIL without it" {
  mkdir -p "$FMH"
  run bash -c 'source <(sed -n "/^cmd_doctor()/,/^}/p" "$1"); FM_ROOT=$2/repo; seed_home() { :; }; herdr() { :; }; cmd_doctor --no-auth' _ "$PKG/home/.local/bin/firstmate" "$FMH"
  [[ "$output" == *"FAIL  browser: no Chrome for Testing in $FMH/browser.env"* ]]
  run hook _fm_browser
  run bash -c 'source <(sed -n "/^cmd_doctor()/,/^}/p" "$1"); FM_ROOT=$2/repo; seed_home() { :; }; herdr() { :; }; cmd_doctor --no-auth' _ "$PKG/home/.local/bin/firstmate" "$FMH"
  [[ "$output" == *"ok    browser mac_arm-$CHROME/"* ]]
}

@test "up in a job's sandbox (the user's own HOME): refused before ~/.claude.json or herdr (anfs-dvzsb)" {
  local lib="${ANFS_TEST_LIB:-$BATS_TEST_DIRNAME/../../../../kernel/distro/lib/anfs}"
  [[ -f "$lib/paths.sh" ]] || skip "no anfs library at $lib"
  mkdir -p "$FMH/repo/.git"
  ANFS_LIB="$lib" ANFS_AGM_SANDBOX=sandbox-guard _ANFS_UNIT_USER_HOME="$HOME" run "$PKG/home/.local/bin/firstmate" up --headless
  [ "$status" -eq 1 ] && [[ "$output" == *"firstmate up (it writes"*"left alone"* ]] || { echo "$output"; false; }
  [ ! -e "$HOME/.claude.json" ]
}
