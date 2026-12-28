#!/usr/bin/env bats
# -n (--dry-run) on what changes the machine: apply, upgrade, space link, space unlink, space apply.
# Each prints the plan (rows of THING CHANGE STATUS DETAIL, STATUS plan) and changes nothing: no file under HOME is made, changed or removed (the
# vaults, links.yml, the record of links, the plugin cache), and curl downloads nothing.
# Run: bats packages/obsidian/tests/dry-run.bats

load helper
setup() {
  ovm_setup
  VAULTS="$XDG_DATA_HOME/anfs/tools/ovm/vaults"
}

# Every path under HOME, with each file's checksum and each link's target
snapshot() {
  (cd "$HOME" && find . -path ./.local/lib -prune -o -print | LC_ALL=C sort | while IFS= read -r f; do
    if [[ -L "$f" ]]; then printf '%s -> %s\n' "$f" "$(readlink "$f")"
    elif [[ -f "$f" ]]; then printf '%s %s\n' "$f" "$(cksum < "$f")"
    else printf '%s\n' "$f"; fi
  done)
}

@test "apply -n and upgrade -n: the plan per vault (placed, enabled, kept, updated), nothing changed, nothing downloaded" {
  ovm create a --no-plugins >/dev/null
  plugin_at a templater-obsidian 0.9.0
  : > "$CURL_LOG"
  local before
  before=$(snapshot)
  run ovm apply -n a
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "${lines[0]}" == "THING "*"CHANGE  STATUS   DETAIL" ]]
  row a/templater-obsidian keep plan "0.9.0: it is there, left as it is (the pin is 1.0.0;"
  row a/obsidian-shellcommands create plan "1.0.0 from github.com/"
  row a/.obsidian/community-plugins.json create plan "enables obsidian-shellcommands obsidian-meta-bind-plugin"
  [[ "${lines[-2]}" == "2 plugin(s) to place, 1 kept, in 1 vault(s); nothing is changed (-n)"* ]]
  [ "${lines[-1]}" = "next: ovm apply a" ]
  # not the run's own words
  not grep -q " done \|If you have not yet" <<< "$output"
  [ "$(snapshot)" = "$before" ]
  [ ! -s "$CURL_LOG" ]

  run ovm upgrade --dry-run
  [ "$status" -eq 0 ]
  row a/templater-obsidian update plan "0.9.0 -> 1.0.0 (its files from github.com/"
  row a/obsidian-shellcommands skip plan "not in this vault (ovm apply places it)"
  not grep -q "Reload app" <<< "$output"
  [ "$(snapshot)" = "$before" ]
  [ ! -s "$CURL_LOG" ]

  # --json: JSON lines only
  run ovm apply -n --json a
  [ "$status" -eq 0 ]
  yq -p json -o yaml '.' <<< "$output" >/dev/null
  [ "$(yq -p json -r 'select(.item == "a/obsidian-shellcommands") | .change + " " + .status' <<< "$output")" = "create plan" ]
  [ "$(snapshot)" = "$before" ]
}

@test "space link -n, unlink -n, apply -n: the plan (links.yml's entry, the link), nothing changed" {
  ovm create notes --no-plugins >/dev/null
  mkdir -p "$VAULTS/notes/spaces/product"
  level acme
  level acme/main
  level acme/main/later -
  local link="$HOME/spaces/acme/main/product" before
  before=$(snapshot)
  run ovm space link -n notes/product acme/main
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  row "notes/product -> acme/main" create plan "declared in ~/.config/anfs/tools/ovm/links.yml (made: no links are declared yet)"
  row "~/spaces/acme/main/product" create plan "a link to ~/.local/share/anfs/tools/ovm/vaults/notes/spaces/product"
  [[ "${lines[-2]}" == "notes/product -> acme/main: to link; nothing is changed (-n)"* ]]
  [ "${lines[-1]}" = "next: ovm space link notes/product acme/main" ]
  [ "${#lines[@]}" -eq 5 ]
  [ "$(snapshot)" = "$before" ]
  run ovm space link -n notes/product acme/main/later
  row "notes/product -> acme/main/later" skip plan "pending: the wsm space is not installed"
  [ "$(snapshot)" = "$before" ]

  # linked for real; then unlink -n and apply -n change nothing
  ovm space link notes/product acme/main >/dev/null
  [ -L "$link" ]
  before=$(snapshot)
  run ovm space link -n notes/product acme/main
  row "notes/product -> acme/main" keep plan "declared already"
  row "~/spaces/acme/main/product" keep plan "linked already"
  run ovm space unlink -n notes/product
  [ "$status" -eq 0 ]
  row "~/spaces/acme/main/product" remove plan "ovm's link to ~/.local/share/anfs/tools/ovm/vaults/notes/spaces/product"
  row "notes/product -> acme/main" remove plan "taken out of ~/.config/anfs/tools/ovm/links.yml"
  [[ "${lines[-2]}" == "notes/product: 1 link(s) to remove; nothing is changed (-n)"* ]]
  [ "$(snapshot)" = "$before" ]
  rm "$link"
  before=$(snapshot)
  run ovm space apply -n
  [ "$status" -eq 0 ]
  row "~/spaces/acme/main/product" create plan "a link to ~/.local/share/anfs/tools/ovm/vaults/notes/spaces/product"
  [ "$(snapshot)" = "$before" ]
  [ ! -e "$link" ]
}

@test "space remove -n: the plan (every link, every entry, the folder kept), nothing changed; without -y the plan before the question" {
  ovm create notes --no-plugins >/dev/null
  mkdir -p "$VAULTS/notes/spaces/product"
  level acme
  level acme/main
  ovm space link notes/product acme/main >/dev/null
  ovm space link notes/product acme >/dev/null
  local before
  before=$(snapshot)
  run ovm space remove -n notes/product
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  row "~/spaces/acme/main/product" remove plan "ovm's link to"
  row "notes/product -> acme/main" remove plan "taken out of ~/.config/anfs/tools/ovm/links.yml"
  row "~/spaces/acme/product" remove plan "ovm's link to"
  row "notes/product -> acme" remove plan "taken out of ~/.config/anfs/tools/ovm/links.yml"
  row "~/.local/share/anfs/tools/ovm/vaults/notes/spaces/product" keep plan "the vault space's folder and its notes"
  [[ "${lines[-2]}" == "notes/product: 2 link(s) to remove; nothing is changed (-n)"* ]]
  [ "${lines[-1]}" = "next: ovm space remove notes/product" ]
  [ "$(snapshot)" = "$before" ]
  run ovm space rm notes/product </dev/null
  [ "$status" -eq 77 ]
  row "~/spaces/acme/main/product" remove plan "ovm's link to"
  [[ "${lines[-1]}" == "ovm: space remove unlinks notes/product from 2 wsm space(s)"* ]]
  [ "$(snapshot)" = "$before" ]
}
