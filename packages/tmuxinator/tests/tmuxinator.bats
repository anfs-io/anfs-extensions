#!/usr/bin/env bats
# anfs/tmuxinator: its mise toml declares tmuxinator (ppm installs it with the other mise tools),
# and tmuxinator reads a content package's project file from ~/.config/tmuxinator/<org>/<name>.yml.
# The project cases need tmuxinator installed (ppm install anfs/tmuxinator) and skip without it;
# they run `tmuxinator list` and `tmuxinator debug`, which print and start nothing, with a fake
# tmux first on PATH (it answers -V and fails on anything else), so no tmux server is reached.
#
#   bats packages/tmuxinator/tests/tmuxinator.bats

setup() {
  PKG="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  T="$BATS_TEST_TMPDIR/t"
  mkdir -p "$T/home/.config/tmuxinator/acme" "$T/bin" "$T/work/alpha" "$T/work/beta"
  T=$(cd -P "$T" && pwd -P)
  cat > "$T/bin/tmux" <<'SH'
#!/bin/sh
[ "$1" = -V ] && { echo "tmux 3.5a"; exit 0; }
echo "fake tmux: $*" >&2; exit 1
SH
  chmod +x "$T/bin/tmux"
}

# tmuxinator in the temp HOME, the fake tmux first on PATH
tx() {
  env -i PATH="$T/bin:$PATH" HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" TERM=xterm-256color \
    timeout 30 tmuxinator "$@" </dev/null
}

need_tmuxinator() {
  command -v tmuxinator >/dev/null && tmuxinator version >/dev/null 2>&1 </dev/null ||
    skip "no tmuxinator (ppm install anfs/tmuxinator)"
}

@test "the mise toml declares tmuxinator through mise's gem backend, as ppm reads it" {
  run yq -p toml -oy -r '.tools // {} | keys | .[]' "$PKG/home/.config/mise/conf.d/tmuxinator.toml"
  [ "$status" -eq 0 ]
  [ "$output" = "gem:tmuxinator" ]
}

@test "package.yml: tmux and ruby, a framework package in the common layer, no hooks" {
  [ "$(yq -r '.depends | join(" ")' "$PKG/package.yml")" = "tmux ruby" ]
  [ "$(yq -r '.meta.layer' "$PKG/package.yml")" = common ]
  [ ! -e "$PKG/install.sh" ]
}

@test "a project in ~/.config/tmuxinator/<org>/ is listed and renders its windows in their roots" {
  need_tmuxinator
  [ "$(env -i PATH="$T/bin:$PATH" sh -c 'command -v tmux')" = "$T/bin/tmux" ]
  cat > "$T/home/.config/tmuxinator/acme/spaces.yml" <<YML
name: acme-spaces
root: $T/work
windows:
  - alpha:
      root: $T/work/alpha
      panes: [echo in-alpha]
  - beta:
      root: $T/work/beta
      panes: [echo in-beta]
YML
  run tx list
  [ "$status" -eq 0 ]
  [[ "$output" == *acme/spaces* ]]
  run tx debug acme/spaces
  [ "$status" -eq 0 ]
  [[ "$output" == *"new-session -d -s acme-spaces"* ]]
  [[ "$output" == *"-n alpha"* && "$output" == *"-n beta"* ]]
  [[ "$output" == *"-c $T/work/alpha "* && "$output" == *"-c $T/work/beta "* ]]
  [[ "$output" == *in-alpha* && "$output" == *in-beta* ]]
}

@test "a project's ERB takes settings from the command line (key=value)" {
  need_tmuxinator
  cat > "$T/home/.config/tmuxinator/acme/one.yml" <<'YML'
name: acme-<%= @settings["space"] %>
root: <%= ENV["HOME"] %>
windows:
  - <%= @settings["space"] %>:
      panes: [echo hi]
YML
  run tx debug acme/one space=alpha
  [ "$status" -eq 0 ]
  [[ "$output" == *"new-session -d -s acme-alpha"* ]]
  [[ "$output" == *"-n alpha"* ]]
}
