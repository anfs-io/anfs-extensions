#!/usr/bin/env bats
bats_require_minimum_version 1.5.0
# pim, run as a person runs it, in a temp HOME with every XDG directory inside it: the catalog's
# blueprints and targets (this source's blueprints/, the fixtures' lgat and lab organisations),
# the deployments in the spaces' repositories (a fake wsm), blueprint validate, deployment apply -n
# (the plan; OpenTofu for real: init and validate reach the OpenTofu registry) and apply (the lab's blueprints, on
# OpenTofu's built-in provider: no account, no network). Credentials: a fake resolver's made-up
# values for test:// references; never a real secret, never a password manager.
#
# anfs's libraries: ANFS_TEST_LIB's (a core checkout's distro/lib/anfs), else ANFS_LIB's, else the
# installed anfs's; it needs blueprints/ and targets/ as kinds (anfs_kind_marker): the kinds
# register's (lib/anfs/kinds.sh), declared here as the installed package's are (its cache).
#   ANFS_TEST_LIB=~/work/pim-kernel/distro/lib/anfs timeout 900 bats tests/pim.bats </dev/null

unset ANFS_JOB _ANFS_JOB_SAID  # a person's ANFS_JOB never reaches a test (lib/anfs/job.sh)

setup_file() {
  # OpenTofu, found once before HOME moves (mise's installs are the person's): its binary
  local t=""
  if command -v mise >/dev/null 2>&1; then
    t=$(mise x opentofu@1.13.9 -- sh -c 'command -v tofu' 2>/dev/null </dev/null) || t=""
  fi
  [[ -n "$t" ]] || t=$(command -v tofu 2>/dev/null) || t=""
  export TEST_PIM_TOFU="$t"
  # python3, for the fake S3 (found before HOME moves too)
  TEST_PYTHON=$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null </dev/null) || TEST_PYTHON=""
  export TEST_PYTHON
  # the providers, fetched once for the file
  export TF_PLUGIN_CACHE_DIR="$BATS_FILE_TMPDIR/plugins"
  mkdir -p "$TF_PLUGIN_CACHE_DIR"
}

setup() {
  PKG="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SRC="$(cd "$PKG/../.." && pwd)"
  FX="$BATS_TEST_DIRNAME/fixtures"
  TOOL="$PKG/home/.local/bin/pim"
  local lib="${ANFS_TEST_LIB:-${ANFS_LIB:-}}" a
  if [[ -z "$lib" ]] && a=$(command -v anfs); then
    a=$(cd -P "${a%/*}" && pwd -P)/${a##*/}
    while [[ ! -d "${a%/*/*}/lib/anfs" && -L "$a" ]]; do
      a=$(cd -P "${a%/*}" && cd -P "$(dirname "$(readlink "$a")")" && pwd -P)/$(basename "$(readlink "$a")")
    done
    lib="${a%/*/*}/lib/anfs"
  fi
  [[ -f "$lib/bash.sh" && -f "$lib/table.sh" ]] || skip "anfs's libraries are not at ${lib:-(no anfs)}"
  grep -q '^anfs_kind_marker()' "$lib/resolve.sh" || skip "anfs's libraries at $lib have no blueprints/ kind (anfs 0.51.0)"
  lib=$(cd -P "$lib" && pwd -P)
  T=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  mkdir -p "$T/home/.config/anfs/tools/pim" "$T/bin"
  ln -s "$PKG/home/.config/anfs/tools/pim/pim.env" "$T/home/.config/anfs/tools/pim/pim.env"
  # nothing of the caller's: its settings, its directories, its colour, an agent harness's
  unset $(for _p in ${_ANFS_TEST_UNSET:-}; do compgen -v "$_p"; done) $(compgen -v PCM_) "${!ANFS_PIM_@}" "${!ANFS_@}" NO_COLOR CLICOLOR CLICOLOR_FORCE FORCE_COLOR TF_CLI_ARGS TF_DATA_DIR
  export HOME="$T/home"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
  export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
  export XDG_RUNTIME_DIR="$T/run"
  export ANFS_LIB="$lib" ANFS_LOG=off ANFS_EVENT_LOG=off COLUMNS=80
  mkdir -p "$XDG_STATE_HOME/anfs/kinds"
  printf '%s\n' "blueprints resource blueprint pim blueprint.yml package=anfs/pim" \
    "targets resource target pim target.yml package=anfs/pim" > "$XDG_STATE_HOME/anfs/kinds/declared"
  export ANFS_PIM_LIB_HOME="$PKG/home/.local/lib/anfs/tools/pim"
  [[ -z "${TEST_PIM_TOFU:-}" ]] || export _PIM_TOFU="$TEST_PIM_TOFU"
  # the organisations: lgat (the fixtures' targets), lab (the tests' blueprints and target, a
  # copy: a test changes it), anfs (this source, its blueprints)
  local s="$XDG_DATA_HOME/anfs/sources"
  mkdir -p "$s/lgat" "$s/lab" "$s/anfs" "$XDG_CONFIG_HOME/anfs"
  cp -R "$FX/lab" "$T/lab"
  ln -s "$FX/lgat" "$s/lgat/anfs"
  ln -s "$T/lab" "$s/lab/anfs"
  ln -s "$SRC" "$s/anfs/extensions"
  cat > "$XDG_CONFIG_HOME/anfs/machine.yml" <<EOF
organizations:
  lgat: {resolve: auto, sources: {anfs: {origin: $FX/lgat}}}
  lab: {resolve: auto, sources: {anfs: {origin: $T/lab}}}
  anfs: {resolve: auto, sources: {extensions: {origin: $SRC}}}
EOF
  # the spaces' repositories: lgat/next's (the worked example) and lab/test's
  cp -R "$FX/repo" "$T/repo"
  cp -R "$FX/lab-repo" "$T/lab-repo"
  export PIM_TEST_REPOS="lgat/next=$T/repo lab/test=$T/lab-repo"
  cp "$FX/fake-wsm" "$T/bin/wsm"
  # fnox, pim's default resolver: a fake that refuses until a test sets it up (PIM_TEST_FNOX)
  cp "$FX/fake-fnox" "$T/bin/fnox"
  export PATH="$T/bin:$PATH"
  STATE="$XDG_STATE_HOME/anfs/tools/pim"
}

needs_tofu() { [[ -n "${_PIM_TOFU:-}" ]] || skip "no OpenTofu (mise x opentofu@1.13.9)"; }

# The widest line of $output
widest() { local l w=0; while IFS= read -r l; do (( ${#l} <= w )) || w=${#l}; done <<< "$output"; echo "$w"; }

# A blueprint <name> in organisation bad's source, its blueprint.yml from stdin; bad is made on
# first use (its categories: web, dns)
bad() {
  local d="$T/bad/blueprints/$1"
  if [[ ! -d "$T/bad" ]]; then
    mkdir -p "$T/bad/blueprints" "$XDG_DATA_HOME/anfs/sources/bad"
    printf 'categories:\n  web: Sites\n  dns: Names\n' > "$T/bad/blueprints/categories.yml"
    ln -s "$T/bad" "$XDG_DATA_HOME/anfs/sources/bad/anfs"
    B="$T/bad" yq -i '.organizations.bad = {"resolve": "auto", "sources": {"anfs": {"origin": strenv(B)}}}' "$XDG_CONFIG_HOME/anfs/machine.yml"
  fi
  mkdir -p "$d"
  cat > "$d/blueprint.yml"
}
# An implementation <provider> of bad's blueprint <name>, its main.tf from stdin
impl() { mkdir -p "$T/bad/blueprints/$1/$2"; cat > "$T/bad/blueprints/$1/$2/main.tf"; }

# A contract with one required input, one optional and one output
contract() {
  bad "$1" <<'EOF'
description: "A test contract"
categories: [web]
inputs:
  hostname: {description: "The hostname", required: true}
  ttl: {description: "Seconds"}
outputs:
  url: {description: "Its URL"}
EOF
}
PROVIDERS='terraform {
  required_providers {
    cloudflare = { source = "cloudflare/cloudflare", version = "~> 5.0" }
  }
}'

# --- the command line ----------------------------------------------------------------------------

@test "help: bare, -h and --help differ, within their sizes and 80 columns" {
  run "$TOOL"
  [ "$status" -eq 0 ]
  local bare="$output"
  (( ${#lines[@]} <= 15 ))
  (( $(widest) <= 80 ))
  run "$TOOL" -h
  [ "$status" -eq 0 ]
  local short="$output"
  (( ${#lines[@]} <= 40 ))
  (( $(widest) <= 80 ))
  run "$TOOL" --help
  [ "$status" -eq 0 ]
  (( ${#lines[@]} <= 80 ))
  (( $(widest) <= 80 ))
  [ "$bare" != "$short" ] && [ "$short" != "$output" ]
  run "$TOOL" deployment apply --help
  [ "$status" -eq 0 ]
  (( ${#lines[@]} <= 60 ))
  run "$TOOL" frobnicate
  [ "$status" -eq 64 ]
  [ "${lines[-1]}" = "next: pim -h" ]
  # plan and apply are deployment apply -n and deployment apply
  run "$TOOL" plan
  [ "$status" -eq 64 ]
  run "$TOOL" apply -n
  [ "$status" -eq 64 ]
}

@test "settings: ANFS_PIM_RESOLVER is declared, empty by default" {
  run "$TOOL" config list
  [ "$status" -eq 0 ]
  [[ "$output" == *ANFS_PIM_RESOLVER*default* ]]
}

# --- blueprints ------------------------------------------------------------------------------------

@test "blueprint list: each blueprint and its implementations; filtered by provider and category" {
  run "$TOOL" list
  [ "$output" = "$("$TOOL" blueprint list)" ]  # the first kind, its noun implicit
  [ "$status" -eq 0 ]
  [[ "$output" == *$'anfs/dns-record\tcloudflare\tdns\t'* ]]
  [[ "$output" == *$'anfs/dns-zone\tcloudflare\tdns\t'* ]]
  [[ "$output" == *$'anfs/static-site\tcloudflare digitalocean\tweb\t'* ]]
  [[ "$output" == *$'anfs/tailnet\ttailscale\tnetwork\t'* ]]
  [[ "$output" == *$'lab/origin\tterraform\ttest\t'* ]]
  run "$TOOL" list --provider=digitalocean
  [ "$output" = $'anfs/static-site\tcloudflare digitalocean\tweb\tA static site: a directory of built files served at a hostname over HTTPS' ]
  run "$TOOL" list --category=dns --columns=blueprint
  [ "$output" = $'anfs/dns-record\nanfs/dns-zone' ]
  run "$TOOL" list --category=network --columns=blueprint
  [ "$output" = anfs/tailnet ]
  run "$TOOL" list --json
  [ "$(yq -p json -r '.[] | select(.blueprint == "anfs/static-site") | .provider | join(",")' <<< "$output")" = cloudflare,digitalocean ]
  [ "$(yq -p json -r '.[] | select(.blueprint == "anfs/static-site") | .source' <<< "$output")" = anfs/extensions ]
  _ANFS_TABLE=aligned _ANFS_TABLE_WIDTH=80 run "$TOOL" list
  [[ "${lines[0]}" == BLUEPRINT*PROVIDERS*CATEGORIES*DESCRIPTION ]]
  (( $(widest) <= 80 ))
}

@test "blueprint list: a higher organisation's blueprint of the same name shadows; its address names each" {
  contract static-site
  impl static-site cloudflare <<EOF
$PROVIDERS
variable "hostname" { type = string }
variable "ttl" { default = 1 }
output "url" { value = var.hostname }
EOF
  # anfs, the toolkit's own organisation, is the last: bad's static-site wins the bare name;
  # anfs's is shadowed, and still anfs/static-site
  run "$TOOL" list --json
  [ "$(yq -p json -r '.[] | select(.blueprint == "bad/static-site") | .shadowed' <<< "$output")" = false ]
  [ "$(yq -p json -r '.[] | select(.blueprint == "anfs/static-site") | .shadowed' <<< "$output")" = true ]
  run "$TOOL" show static-site --json
  [ "$(yq -p json -r '.blueprint' <<< "$output")" = bad/static-site ]
  run "$TOOL" show anfs/static-site --json
  [ "$(yq -p json -r '.description' <<< "$output")" = "A static site: a directory of built files served at a hostname over HTTPS" ]
}

@test "blueprint show: the contract (inputs, outputs) and the implementations" {
  run "$TOOL" show anfs/static-site --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.provider | join(",")' <<< "$output")" = cloudflare,digitalocean ]
  [ "$(yq -p json -r '[.input[] | .name + ":" + (.required | tostring) + ":" + (.path | tostring)] | join(" ")' <<< "$output")" = "hostname:true:false assets:true:true" ]
  [ "$(yq -p json -r '[.output[].name] | join(" ")' <<< "$output")" = "url origin" ]
  run "$TOOL" show anfs/nothing
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "pim: blueprint 'anfs/nothing' not found" ]
}

@test "blueprint validate: the shipped blueprints pass (warnings for extras with no default), in the group's rows" {
  needs_tofu
  run "$TOOL" validate anfs/dns-zone anfs/dns-record anfs/static-site anfs/tailnet
  [ "$status" -eq 0 ]
  [[ "$output" != *$'\tfail\t'* ]]
  [[ "$output" == *$'anfs/static-site\tcontract\tok\tcontract: 2 inputs, 2 outputs; categories on the list'* ]]
  [[ "$output" == *$'anfs/static-site/cloudflare\textras\twarn\tproviders cloudflare; extras with no default: account_id'* ]]
  [[ "$output" == *$'anfs/static-site/digitalocean\textras\twarn\tproviders digitalocean; extras with no default: repository'* ]]
  [[ "$output" == *$'anfs/dns-record/cloudflare\timplementation\tok\tproviders cloudflare; every input and output, 1 extras'* ]]
  [[ "$output" == *$'anfs/tailnet\tcontract\tok\tcontract: 5 inputs, 4 outputs; categories on the list'* ]]
  [[ "$output" == *$'anfs/tailnet/tailscale\timplementation\tok\tproviders tailscale; every input and output, 2 extras'* ]]
  # the group's: --strict makes a warn fail; every blueprint (the default subject), --json's fields
  run "$TOOL" validate --strict anfs/static-site
  [ "$status" -eq 1 ]
  run "$TOOL" validate --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '[.[] | select(.status == "fail")] | length' <<< "$output")" = 0 ]
  [[ "$(yq -p json -r '.[] | select(.thing == "anfs/static-site/cloudflare") | .file' <<< "$output")" == */blueprints/static-site/cloudflare ]]
  # a checkout's blueprint, by its directory
  run "$TOOL" validate "$SRC/blueprints/dns-zone"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$SRC/blueprints/dns-zone"$'\tcontract\tok\t'* ]]
  # the old command is gone
  run "$TOOL" blueprint check
  [ "$status" -eq 64 ]
}

@test "blueprint validate is static: no OpenTofu here is a skip row (never fetched), the contract still read" {
  printf '#!/bin/sh\nexit 1\n' > "$T/bin/mise"
  chmod +x "$T/bin/mise"
  _PIM_TOFU= run "$TOOL" validate anfs/static-site --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.[] | select(.thing == "anfs/static-site") | .status' <<< "$output")" = ok ]
  [ "$(yq -p json -r '.[] | select(.thing == "anfs/static-site/cloudflare") | .rule + " " + .status + " " + .fix' <<< "$output")" = "hcl skip mise install opentofu@1.13.9" ]
}

@test "blueprint validate fails: a missing input, an optional one without a default, a missing output, a sensitive one not sensitive" {
  needs_tofu
  contract site
  impl site cloudflare <<EOF
$PROVIDERS
variable "ttl" { type = number }
output "other" { value = 1 }
EOF
  run "$TOOL" validate bad/site
  [ "$status" -eq 1 ]
  [[ "$output" == *$'bad/site\tcontract\tok\t'* ]]
  [[ "$output" == *$'bad/site/cloudflare\tinput\tfail\t'"no variable for input 'hostname'"* ]]
  [[ "$output" == *"input 'ttl' is optional in the contract: its variable needs a default"* ]]
  [[ "$output" == *"no output 'url'"* ]]
  bad secret <<'EOF'
description: "A secret"
inputs:
  token: {required: true, sensitive: true}
outputs:
  id: {}
EOF
  impl secret cloudflare <<EOF
$PROVIDERS
variable "token" { type = string }
output "id" { value = 1 }
EOF
  run "$TOOL" validate bad/secret
  [ "$status" -eq 1 ]
  [[ "$output" == *"input 'token' is sensitive in the contract: its variable needs sensitive = true"* ]]
}

@test "blueprint validate fails: an unknown category (did you mean), no implementation, no providers, HCL that does not parse" {
  needs_tofu
  bad typo <<'EOF'
description: "A typo"
categories: [wbe, nothing]
outputs:
  id: {}
EOF
  run "$TOOL" validate bad/typo
  [ "$status" -eq 1 ]
  [[ "$output" == *"category 'wbe' is not on the list (did you mean web?)"* ]]
  [[ "$output" == *"category 'nothing' is not on the list"* ]]
  [[ "$output" == *"no implementation: a folder per provider beside blueprint.yml"* ]]
  bad bare <<'EOF'
description: "No providers"
outputs:
  id: {}
EOF
  impl bare plain <<'EOF'
output "id" { value = 1 }
EOF
  impl bare broken <<'EOF'
variable "x" {
EOF
  run "$TOOL" validate bad/bare
  [ "$status" -eq 1 ]
  [[ "$output" == *$'bad/bare/plain\tproviders\tfail\tno required_providers: an implementation names its providers'* ]]
  [[ "$output" == *$'bad/bare/broken\thcl\tfail\tError: Unclosed configuration block'* ]]
  bad keys <<'EOF'
description: "A key pim does not read"
provides: static-site
outputs:
  id: {}
EOF
  run "$TOOL" validate bad/keys
  [ "$status" -eq 1 ]
  [[ "$output" == *"blueprint.yml: not a key pim reads: provides"* ]]
}

# --- targets and deployments ---------------------------------------------------------------------

@test "categories: a blueprint names its source's and those below it (anfs's), never another organisation's beside it (anfs-s1y2f)" {
  needs_tofu
  bad cats <<'YML'
description: "Categories of other sources"
categories: [network, web, test]
outputs:
  id: {}
YML
  impl cats terraform <<'TF'
terraform {
  required_providers {
    terraform = { source = "terraform.io/builtin/terraform" }
  }
}
output "id" { value = 1 }
TF
  run "$TOOL" validate bad/cats
  [ "$status" -eq 1 ]
  # network: anfs's (below every organisation); web: bad's own; test: lab's, beside it
  [[ "$output" == *$'bad/cats\tcategory\tfail\tcategory \'test\' is not on the list'* ]]
  [[ "$output" != *"'network'"* && "$output" != *"'web'"* ]]
}

@test "target list and show: provider, account, the credentials' names; never a reference's value" {
  run "$TOOL" target list
  [ "$status" -eq 0 ]
  [[ "$output" == *$'lgat/cloudflare\tcloudflare\t0123456789abcdef0123456789abcdef\t'* ]]
  [[ "$output" == *$'lgat/digitalocean\tdigitalocean\tlgat\t'* ]]
  run "$TOOL" target show lgat/digitalocean
  [ "$status" -eq 0 ]
  [[ "$output" == *"DIGITALOCEAN_TOKEN"* ]]
  [[ "$output" != *"test://"* ]]
  run "$TOOL" target show lgat/cloudflare --json
  [ "$(yq -p json -r '.input[0].name + "=" + .input[0].value' <<< "$output")" = account_id=0123456789abcdef0123456789abcdef ]
  [ "$(yq -p json -r '.credential | join(",")' <<< "$output")" = CLOUDFLARE_API_TOKEN ]
  # the tailnet blueprint's target: the tailnet's id is config's, the OAuth client two references
  run "$TOOL" target show lgat/tailscale --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.provider' <<< "$output")" = tailscale ]
  [ "$(yq -p json -r '.credential | join(",")' <<< "$output")" = TAILSCALE_OAUTH_CLIENT_ID,TAILSCALE_OAUTH_CLIENT_SECRET ]
  [[ "$output" == *T1a2b3c4d5CNTRL* ]]
  [[ "$output" != *"test://"* ]]
}

@test "deployment path and cd: a deployment's directory by address or name; none: the active space's, else where a new one goes" {
  run "$TOOL" deployment path lgat/next/www
  [ "$status" -eq 0 ]
  [ "$output" = "$T/repo/deployments" ]
  run "$TOOL" deployment path origin
  [ "$output" = "$T/lab-repo/deployments" ]
  run "$TOOL" deployment path nope
  [ "$status" -eq 1 ]
  [[ "$output" == *"deployment 'nope' not found"* ]]
  run "$TOOL" __complete deployment cd ''
  [[ $'\n'"$output"$'\n' == *$'\n'lgat/next/www$'\n'* ]]
  # none: the active space's deployments (the directory's space), else wsm's write repository
  local spaces="$XDG_DATA_HOME/anfs/organizations/lgat/spaces"
  mkdir -p "$spaces/next/sub" "$spaces/empty" "$T/empty-repo/deployments"
  printf 'name: next\n' > "$spaces/next/space.yml"
  printf 'name: empty\n' > "$spaces/empty/space.yml"
  cd "$spaces/next/sub"
  run "$TOOL" deployment path
  [ "$status" -eq 0 ]
  [ "$output" = "$T/repo/deployments" ]
  cd "$spaces/empty"
  run "$TOOL" deployment path
  [ "$status" -eq 1 ]
  [[ "$output" == *"lgat/empty has no deployments"* ]]
  PIM_TEST_WRITE="lgat/next=$T/repo lgat/empty=$T/empty-repo" run "$TOOL" deployment path
  [ "$status" -eq 0 ]
  [ "$output" = "$T/empty-repo/deployments" ]
  cd "$T"
  run "$TOOL" deployment path
  [ "$status" -eq 1 ]
  [[ "$output" == *"in no space: name a deployment"* ]]
  # a space whose deployments are in two of its repositories: named, never chosen
  mkdir -p "$T/repo2/deployments" && printf 'blueprint: anfs/dns-record\ntarget: lgat/cloudflare\n' > "$T/repo2/deployments/mail.yml"
  cd "$spaces/next"
  PIM_TEST_REPOS="$PIM_TEST_REPOS lgat/next=$T/repo2" run "$TOOL" deployment path
  [ "$status" -eq 1 ]
  [[ "$output" == *"lgat/next's deployments are in more than one repository"* ]]
  # the cd: core's shell function, through pim deployment path
  local sh="$ANFS_LIB/../../../packages/core/home/.config/sh/10-lib/anfs.sh"
  [[ -f "$sh" ]] || sh="$(dirname "$ANFS_LIB")/../../packages/core/home/.config/sh/10-lib/anfs.sh"
  [[ -f "$sh" ]] || skip "anfs/core's shell library is not beside $ANFS_LIB"
  run "$TOOL" deployment cd www
  [ "$status" -eq 69 ]
  [[ "$output" == *'cd "$(pim deployment path www)"'* ]]
  run bash -c "PATH='$PKG/home/.local/bin':\$PATH ANFS_PACKAGE_ROOT='$PKG/home' ANFS_CLI_SHELL=bash _ANFS_SHELL_LIB='$ANFS_LIB' XDG_CACHE_HOME='$BATS_TEST_TMPDIR/cache'
    . '${sh%/*}/anfs-shell.sh'; . '$sh'; . '$PKG/home/.config/sh/20-tools/pim.sh'
    pim deployment cd lgat/next/www && pwd -P; cd '$spaces/next/sub' && pim deployment cd && pwd -P; pim deployment cd nope 2>/dev/null || echo refused-\$?; pwd -P"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "$T/repo/deployments" ]
  [ "${lines[1]}" = "$T/repo/deployments" ]
  [ "${lines[2]}" = refused-1 ]
  [ "${lines[3]}" = "$T/repo/deployments" ]
}

@test "deployment list and show: found through the spaces' repositories, addressed <space>/<name>" {
  run "$TOOL" deployment list
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'lab/test/origin\t-\tlab/origin\tlab/here' ]
  [ "${lines[2]}" = $'lgat/next/site\t-\tanfs/static-site\tlgat/digitalocean' ]
  [ "${lines[3]}" = $'lgat/next/www\t-\tanfs/dns-record\tlgat/cloudflare' ]
  run "$TOOL" deployment show www --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.reference[0].name + " " + .reference[0].from' <<< "$output")" = "content lgat/next/site.origin" ]
  [ "$(yq -p json -r '.state' <<< "$output")" = "$STATE/lgat/next/www" ]
  # a name in two spaces: the address names one
  cp "$T/repo/deployments/www.yml" "$T/lab-repo/deployments/www.yml"
  run "$TOOL" deployment show www
  [ "$status" -eq 1 ]
  [[ "$output" == *"deployment 'www' is more than one: lab/test/www, lgat/next/www"* ]]
}

# --- the plan (apply -n) ------------------------------------------------------------------------------------------

@test "apply -n, no credentials: the worked example's root modules and tfvars, site before www, refused: stopped before planning, waiting" {
  needs_tofu
  run --separate-stderr "$TOOL" deployment apply -n lgat/next/www lgat/next/site
  [ "$status" -eq 1 ]
  # dependency order: site (www refers to site.origin) first
  [ "${lines[0]}" = "THING           CHANGE  STATUS   DETAIL" ]
  [[ "${lines[1]}" == "lgat/next/site  create  refused  digitalocean: root module and tfvars written, tofu init and validate passed; stopped before planning: DIGITALOCEAN_TOKEN did not resolve"* ]]
  [[ "${lines[2]}" == "lgat/next/www   create  refused  cloudflare: root module and tfvars written, tofu init and validate passed; waiting for lgat/next/site.origin (apply it, then pim deployment apply -n lgat/next/www)" ]]
  [ "${lines[3]}" = "Planned 0, stopped before planning 1, waiting 1, failed 0; nothing is changed (-n)" ]
  [[ "$stderr" == *"stopped before planning 1: their targets' credentials did not resolve"* ]]
  [[ "$stderr" == *"1 waiting: a deployment they refer to has no outputs yet"* ]]
  local site="$STATE/lgat/next/site" www="$STATE/lgat/next/www"
  # the root module: the provider from the target, the module by its local path, the outputs
  grep -q '^provider "digitalocean" {$' "$site/main.tf"
  grep -q '^module "static-site" {$' "$site/main.tf"
  grep -qx '  source = "../../../../../../../share/anfs/sources/anfs/extensions/blueprints/static-site/digitalocean"' "$site/main.tf"
  grep -qx '  hostname = var.hostname' "$site/main.tf"
  grep -q '^output "origin" {$' "$site/main.tf"
  grep -qx '      source  = "digitalocean/digitalocean"' "$site/main.tf"
  # the tfvars: the deployment's inputs, assets made absolute
  [ "$(yq -p json -r '.hostname' "$site/terraform.tfvars.json")" = www.lgat.io ]
  [ "$(yq -p json -r '.assets' "$site/terraform.tfvars.json")" = "$T/repo/site/dist" ]
  # www: the target's account_id is not one of dns-record's variables, so not passed; site.origin
  # has no value yet: no placeholder, the input left out, the deployment waiting on it
  [ "$(yq -p json -r 'has("content")' "$www/terraform.tfvars.json")" = false ]
  grep -qx '  content = var.content' "$www/main.tf"
  [ "$(yq -p json -r 'has("account_id")' "$www/terraform.tfvars.json")" = false ]
  [ "$(yq -p json -r '.proxied' "$www/terraform.tfvars.json")" = true ]
  grep -q '^provider "cloudflare" {$' "$www/main.tf"
  [ "$(yq -r '.status + " " + (.waiting_for | join(","))' "$www/record.yml")" = "waiting lgat/next/site.origin" ]
  [ "$(yq -r '.blueprint + " " + .implementation + " " + .target' "$site/record.yml")" = "anfs/static-site digitalocean lgat/digitalocean" ]
  [ -n "$(yq -r '.commit' "$site/record.yml")" ]
  [ ! -e "$site/plan.tfplan" ]
  run "$TOOL" deployment list --status=validated,waiting --columns=deployment,status
  [ "$output" = $'lgat/next/site\tvalidated\nlgat/next/www\twaiting' ]
  # the folder rule and its mode
  [ "$(stat -f %Lp "$site" 2>/dev/null || stat -c %a "$site")" = 700 ]
}

@test "apply -n, credentials resolved (the fake resolver): saved plans; no value of theirs in any file" {
  needs_tofu
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  run --separate-stderr "$TOOL" deployment apply -n lgat/next/site lgat/next/www
  [ "$status" -eq 1 ]
  [[ "${lines[1]}" == "lgat/next/site  create  plan     digitalocean: saved plan (0 to import, "*" to add, 0 to change, 0 to destroy)" ]]
  [[ "${lines[2]}" == "lgat/next/www   create  refused  cloudflare: "*"waiting for lgat/next/site.origin"* ]]
  [ -f "$STATE/lgat/next/site/plan.tfplan" ]
  run grep -rl -e 'fake-testlgat' "$STATE" "$T/repo"
  [ "$status" -eq 1 ]
  # www waits: there is no plan to apply
  run "$TOOL" deployment apply -y lgat/next/www
  [ "$status" -eq 1 ]
  [[ "$output" == *"lgat/next/www"*refused*"no saved plan (waiting): pim deployment apply -n lgat/next/www"* ]]
}

@test "apply -n: the implementation the target picks, implementation: over it, and what is refused" {
  needs_tofu
  # a target whose provider no implementation has
  mkdir -p "$T/lab/targets/aws"
  printf 'provider: aws\n' > "$T/lab/targets/aws/target.yml"
  printf 'blueprint: anfs/static-site\ntarget: lab/aws\ninputs: {hostname: x, assets: .}\n' > "$T/lab-repo/deployments/nowhere.yml"
  run "$TOOL" deployment apply -n nowhere
  [ "$status" -eq 1 ]
  [[ "$output" == *"anfs/static-site has no implementation for aws (it has: cloudflare, digitalocean)"* ]]
  # an input that is no variable of the implementation
  printf 'blueprint: lab/pointer\ntarget: lab/here\ninputs: {to: x, from: y}\n' > "$T/lab-repo/deployments/extra.yml"
  run "$TOOL" deployment apply -n extra
  [ "$status" -eq 1 ]
  [[ "$output" == *"input 'from' is not a variable of lab/pointer's terraform implementation"* ]]
  # a required variable with no value
  printf 'blueprint: lab/pointer\ntarget: lab/here\n' > "$T/lab-repo/deployments/empty.yml"
  run "$TOOL" deployment apply -n empty
  [ "$status" -eq 1 ]
  [[ "$output" == *"input 'to' has no value"* ]]
  # implementation: names a folder the provider would not
  printf 'blueprint: lab/pointer\ntarget: lab/here\nimplementation: elsewhere\ninputs: {to: x}\n' > "$T/lab-repo/deployments/named.yml"
  run "$TOOL" deployment apply -n named
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/pointer has no implementation for elsewhere (it has: terraform)"* ]]
  # a cycle of references
  printf 'blueprint: lab/pointer\ntarget: lab/here\ninputs: {to: b.points_to}\n' > "$T/lab-repo/deployments/a.yml"
  printf 'blueprint: lab/pointer\ntarget: lab/here\ninputs: {to: a.points_to}\n' > "$T/lab-repo/deployments/b.yml"
  run "$TOOL" deployment apply -n a
  [ "$status" -eq 1 ]
  [[ "$output" == *"a cycle of references through lab/test/a"* ]]
}

# A target lab/vault whose credential is an op:// reference, and a deployment lab/test/vaulted on
# it whose sensitive input is one too; fnox (the fake) set up to answer them
vaulted() {
  mkdir -p "$T/lab/targets/vault" "$T/fnox"
  printf 'provider: terraform\ncredentials:\n  LAB_TOKEN: "op://lab/vault/token"\n' > "$T/lab/targets/vault/target.yml"
  printf 'blueprint: lab/origin\ntarget: lab/vault\ninputs: {name: v, secret: "op://lab/vault/secret"}\n' > "$T/lab-repo/deployments/vaulted.yml"
  export PIM_TEST_FNOX="$T/fnox"
}

@test "credentials by fnox (the default): one call a run, a config of references only, removed after; no value in a file" {
  needs_tofu
  vaulted
  [ "$(command -v fnox)" = "$T/bin/fnox" ]
  run --separate-stderr "$TOOL" deployment apply -n lab/test/vaulted
  [ "$status" -eq 0 ]
  [[ "${lines[1]}" == "lab/test/vaulted  create  plan     terraform: saved plan (0 to import, 1 to add, 0 to change, 0 to destroy)" ]]
  # one call for the target's credential and the sensitive input
  [ "$(wc -l < "$T/fnox/calls" | tr -d ' ')" = 1 ]
  local cfg
  read -r _ cfg _ < "$T/fnox/calls"
  [ "$(cut -d' ' -f3- "$T/fnox/calls")" = "export -f json PIM_0 PIM_1" ]
  # the config: the references and their manager, never a value; gone once the run is done
  grep -qx '\[providers.pim_1password\]' "$T/fnox/config.toml"
  grep -qx 'type = "1password"' "$T/fnox/config.toml"
  grep -q 'value = "op://lab/vault/token"' "$T/fnox/config.toml"
  grep -q 'value = "op://lab/vault/secret"' "$T/fnox/config.toml"
  ! grep -q fake-op "$T/fnox/config.toml"
  [ ! -e "$cfg" ] && [ ! -e "${cfg%/*}" ]
  # applied: fnox once more; the values in no file but the state and the saved plan (anfs-2ee4)
  run "$TOOL" deployment apply -y lab/test/vaulted
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/vaulted  create  done     terraform; outputs: host"* ]]
  [ "$(wc -l < "$T/fnox/calls" | tr -d ' ')" = 2 ]
  run grep -rl -e 'fake-op' "$STATE" "$T/lab-repo" "$T/lab"
  [[ -z "$(printf '%s\n' "$output" | grep -v -e '/terraform.tfstate' || true)" ]]
}

@test "credentials by fnox: its failure, a reference no manager takes, one not plain text: stopped before planning, why said" {
  needs_tofu
  vaulted
  PIM_TEST_FNOX_FAIL=1 run "$TOOL" deployment apply -n lab/test/vaulted
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/vaulted  create  refused  terraform: "*"stopped before planning: LAB_TOKEN TF_VAR_secret did not resolve (fnox did not resolve them: [ERROR] 1Password: item not found)"* ]]
  [ ! -e "$STATE/lab/test/vaulted/plan.tfplan" ]
  # a scheme no manager takes: fnox is not called
  : > "$T/fnox/calls"
  yq -i '.inputs.secret = "test://lab/secret"' "$T/lab-repo/deployments/vaulted.yml"
  run "$TOOL" deployment apply -n lab/test/vaulted
  [ "$status" -eq 1 ]
  [[ "$output" == *"no secrets manager takes the reference of TF_VAR_secret (fnox: op=1password; or ANFS_PIM_RESOLVER)"* ]]
  [ ! -s "$T/fnox/calls" ]
  yq -i '.inputs.secret = "op://lab/va\"ult"' "$T/lab-repo/deployments/vaulted.yml"
  run "$TOOL" deployment apply -n lab/test/vaulted
  [ "$status" -eq 1 ]
  [[ "$output" == *"no secrets manager takes the reference of TF_VAR_secret"* ]]
  [ ! -s "$T/fnox/calls" ]
  # ANFS_PIM_RESOLVER over fnox: the other command, fnox never called
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  run "$TOOL" deployment apply -n lab/test/origin
  [ "$status" -eq 0 ]
  [ ! -s "$T/fnox/calls" ]
}

@test "imports: what exists adopted, never created: an import block each, planned as imports (no add), applied once, then no change" {
  needs_tofu
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  printf 'blueprint: lab/origin\ntarget: lab/here\ninputs: {name: alpha}\nimports:\n  terraform_data.this: "adopted-0123"\n' > "$T/lab-repo/deployments/adopted.yml"
  run "$TOOL" deployment show lab/test/adopted --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.import[0].address + " " + .import[0].id' <<< "$output")" = "terraform_data.this adopted-0123" ]
  run --separate-stderr "$TOOL" deployment apply -n lab/test/adopted
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = "lab/test/adopted  update  plan     terraform: saved plan (1 to import, 0 to add, 1 to change, 0 to destroy)" ]
  local st="$STATE/lab/test/adopted"
  grep -A2 '^import {$' "$st/main.tf" | grep -qx '  to = module.origin.terraform_data.this'
  grep -A2 '^import {$' "$st/main.tf" | grep -qx '  id = "adopted-0123"'
  [ "$(yq -r '.changes.import' "$st/record.yml")" = 1 ]
  [ "$(yq -r '.changes.add' "$st/record.yml")" = 0 ]
  run "$TOOL" deployment apply -y lab/test/adopted
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/adopted  update  done     terraform; imported 1; outputs: host"* ]]
  [ "$(yq -p json -r '.resources[0].instances[0].attributes.id' "$st/terraform.tfstate")" = adopted-0123 ]
  # planned again, the import still there: a no-op (the resource is in the state)
  run "$TOOL" deployment apply -n lab/test/adopted
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/adopted  update  plan     terraform: saved plan (0 to import, 0 to add, 0 to change, 0 to destroy)"* ]]
}

@test "imports: a plan that would replace what it imports is refused, no plan saved; an address that is none refused" {
  needs_tofu
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  mkdir -p "$T/lab/blueprints/replaced/terraform"
  printf 'description: "Replaced when imported (a test)"\ncategories: [test]\ninputs:\n  name: {description: "The name", required: true}\noutputs:\n  id: {description: "Its id"}\n' > "$T/lab/blueprints/replaced/blueprint.yml"
  cat > "$T/lab/blueprints/replaced/terraform/main.tf" <<'TF'
terraform {
  required_providers {
    terraform = { source = "terraform.io/builtin/terraform" }
  }
}
variable "name" { type = string }
resource "terraform_data" "this" { triggers_replace = var.name }
output "id" { value = terraform_data.this.id }
TF
  printf 'blueprint: lab/replaced\ntarget: lab/here\ninputs: {name: x}\nimports: {terraform_data.this: live-0123}\n' > "$T/lab-repo/deployments/live.yml"
  run "$TOOL" deployment apply -n lab/test/live
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/live  update  failed   it would replace terraform_data.this, which it imports (a live resource destroyed and made again): no plan saved"* ]]
  [ ! -e "$STATE/lab/test/live/plan.tfplan" ]
  [ "$(yq -r '.status' "$STATE/lab/test/live/record.yml")" = failed ]
  # an address that is none, an id that is no string; one the implementation lacks: tofu's refusal
  printf 'blueprint: lab/origin\ntarget: lab/here\ninputs: {name: x}\nimports: {"not an address": x}\n' > "$T/lab-repo/deployments/live.yml"
  run "$TOOL" deployment apply -n lab/test/live
  [ "$status" -eq 1 ]
  [[ "$output" == *"imports: 'not an address' is not a resource's address in its implementation"* ]]
  printf 'blueprint: lab/origin\ntarget: lab/here\ninputs: {name: x}\nimports: {terraform_data.this: [1]}\n' > "$T/lab-repo/deployments/live.yml"
  run "$TOOL" deployment apply -n lab/test/live
  [ "$status" -eq 1 ]
  [[ "$output" == *"imports: terraform_data.this's id is no string"* ]]
  printf 'blueprint: lab/origin\ntarget: lab/here\ninputs: {name: x}\nimports: {terraform_data.nope: x}\n' > "$T/lab-repo/deployments/live.yml"
  run "$TOOL" deployment apply -n lab/test/live
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/live  update  failed   tofu "*" failed"* ]]
  [ ! -e "$STATE/lab/test/live/plan.tfplan" ]
}

# A target lab/stored, its state in s3 at a closed loopback port (nothing leaves the machine), and
# a deployment lab/test/kept on it
stored() {
  mkdir -p "$T/lab/targets/stored"
  cat > "$T/lab/targets/stored/target.yml" <<'YML'
description: "Here, its state in s3 (a test: a closed loopback port)"
provider: terraform
credentials:
  LAB_TOKEN: "test://lab/token"
state:
  backend: s3
  config:
    bucket: lab-state
    region: auto
    endpoints: {s3: "http://127.0.0.1:9"}
    use_path_style: true
    skip_credentials_validation: true
    skip_region_validation: true
    skip_requesting_account_id: true
    skip_metadata_api_check: true
    skip_s3_checksum: true
    max_retries: 0
  credentials:
    AWS_ACCESS_KEY_ID: "test://lab/state/key-id"
    AWS_SECRET_ACCESS_KEY: "test://lab/state/secret"
YML
  printf 'blueprint: lab/origin\ntarget: lab/stored\ninputs: {name: kept}\n' > "$T/lab-repo/deployments/kept.yml"
}

@test "state in s3: the target's backend in the root module, a key per deployment; its credentials' names, never a value" {
  needs_tofu
  stored
  run "$TOOL" target show lab/stored --json
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.backend' <<< "$output")" = s3 ]
  [ "$(yq -p json -r '.state_credential | join(",")' <<< "$output")" = AWS_ACCESS_KEY_ID,AWS_SECRET_ACCESS_KEY ]
  [ "$(yq -p json -r '.credential | join(",")' <<< "$output")" = LAB_TOKEN ]
  # a map in the state's config (endpoints), shown as JSON
  [ "$(yq -p json -r '.state_config[] | select(.name == "endpoints") | .value' <<< "$output")" = '{"s3":"http://127.0.0.1:9"}' ]
  [[ "$output" != *"test://"* ]]
  run "$TOOL" target show lab/here --json
  [ "$(yq -p json -r '.backend' <<< "$output")" = local ]
  # not resolved: written, init without the backend (never reached), validated
  export PIM_TEST_SPY="$T/spy" _PIM_TOFU="$FX/spy-tofu"
  run "$TOOL" deployment apply -n lab/test/kept
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/kept  create  refused  terraform: "*"stopped before planning: LAB_TOKEN PIM_STATE_AWS_ACCESS_KEY_ID PIM_STATE_AWS_SECRET_ACCESS_KEY did not resolve"* ]]
  local st="$STATE/lab/test/kept"
  grep -qx '  backend "s3" {' "$st/main.tf"
  grep -qx '    bucket = "lab-state"' "$st/main.tf"
  grep -qx '    endpoints = {"s3":"http://127.0.0.1:9"}' "$st/main.tf"
  grep -qx '    use_path_style = true' "$st/main.tf"
  grep -qx '    key = "lab/test/kept/terraform.tfstate"' "$st/main.tf"
  grep -qx '    profile = "pim-state"' "$st/main.tf"
  grep -qxF '    shared_config_files = ["aws-state.config"]' "$st/main.tf"
  grep -qxF "credential_process = '$ANFS_PIM_LIB_HOME/state-credentials'" "$st/aws-state.config"
  [ "$(yq -r '.backend' "$st/record.yml")" = "s3 lab-state/lab/test/kept/terraform.tfstate" ]
  grep -qx 'init -no-color -input=false -backend=false' "$T/spy"
  run grep -c '^init' "$T/spy"
  [ "$output" = 1 ]
  [ ! -e "$st/terraform.tfstate" ]
  run "$TOOL" deployment show lab/test/kept --json
  [ "$(yq -p json -r '.backend' <<< "$output")" = "s3 lab-state/lab/test/kept/terraform.tfstate" ]
  run "$TOOL" deployment show lab/test/origin --json
  [ "$(yq -p json -r '.backend' <<< "$output")" = local ]
  # resolved (the fake resolver): init again, with the backend and its credentials in tofu's
  # environment alone; the closed port refuses it, so nothing is planned
  : > "$T/spy"
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  run "$TOOL" deployment apply -n lab/test/kept
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/kept  create  failed   tofu init with the s3 backend failed"* ]]
  grep -qx 'init -no-color -input=false -backend=false' "$T/spy"
  # under names of their own, read by the backend's profile alone (never the provider's AWS_*)
  grep -qx 'init -no-color -input=false +PIM_STATE_AWS_ACCESS_KEY_ID +PIM_STATE_AWS_SECRET_ACCESS_KEY' "$T/spy"
  ! grep -q '^plan' "$T/spy"
  [ ! -e "$st/plan.tfplan" ]
  run grep -rl -e 'fake-testlab' "$STATE" "$T/lab-repo" "$T/lab"
  [ "$status" -eq 1 ]
}

@test "state in s3: a local state under it is refused, never moved; a key, another backend, its credentials' names refused" {
  needs_tofu
  stored
  mkdir -p "$STATE/lab/test/kept"
  echo '{"version": 4}' > "$STATE/lab/test/kept/terraform.tfstate"
  run "$TOOL" deployment apply -n lab/test/kept
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/kept  create  failed   its state is local ("*"terraform.tfstate) and its target lab/stored keeps state in s3: pim never moves state"* ]]
  [ "$(cat "$STATE/lab/test/kept/terraform.tfstate")" = '{"version": 4}' ]
  local f="$T/lab/targets/stored/target.yml"
  yq -i '.state.config.key = "mine"' "$f"
  run "$TOOL" target show lab/stored
  [ "$status" -eq 1 ]
  [[ "$output" == *"state's key is pim's"* ]]
  yq -i 'del(.state.config.key) | .state.backend = "gcs"' "$f"
  run "$TOOL" target show lab/stored
  [ "$status" -eq 1 ]
  [[ "$output" == *"state's backend 'gcs' is not one pim writes (local, s3)"* ]]
  yq -i '.state.backend = "s3" | .state.credentials.LAB_TOKEN = "test://x"' "$f"
  run "$TOOL" target show lab/stored
  [ "$status" -eq 1 ]
  [[ "$output" == *"state's credential 'LAB_TOKEN' is not one the s3 backend takes (AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN)"* ]]
  yq -i 'del(.state.credentials.LAB_TOKEN) | del(.state.credentials.AWS_SECRET_ACCESS_KEY)' "$f"
  run "$TOOL" target show lab/stored
  [ "$status" -eq 1 ]
  [[ "$output" == *"state's credentials: AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY, both, or neither"* ]]
  yq -i '.state.credentials.AWS_SECRET_ACCESS_KEY = "test://y" | .state.config.secret_key = "plain"' "$f"
  run "$TOOL" target show lab/stored
  [ "$status" -eq 1 ]
  [[ "$output" == *"state's config: secret_key: its credentials are state's credentials"* ]]
  # none: the backend reads the provider's environment (one account), no profile written
  yq -i 'del(.state.config.secret_key) | del(.state.credentials)' "$f"
  run "$TOOL" target show lab/stored
  [ "$status" -eq 0 ]
  rm -f "$STATE/lab/test/kept/terraform.tfstate"
  run "$TOOL" deployment apply -n lab/test/kept
  ! grep -q 'profile' "$STATE/lab/test/kept/main.tf"
  [ ! -e "$STATE/lab/test/kept/aws-state.config" ]
}

@test "state in s3, an AWS provider's keys beside it (anfs-s1y2f): the backend signs with the state's own, never the provider's" {
  needs_tofu
  [[ -n "${TEST_PYTHON:-}" ]] || skip "no python3 (the fake S3)"
  stored
  local f="$T/lab/targets/stored/target.yml"
  # the provider's AWS keys and the state's (another account: R2) under the same names
  yq -i '.credentials = {"AWS_ACCESS_KEY_ID": "test://lab/provider/key-id", "AWS_SECRET_ACCESS_KEY": "test://lab/provider/secret"}' "$f"
  run "$TOOL" target show lab/stored --json
  [ "$status" -eq 0 ]
  "$TEST_PYTHON" -I "$FX/fake-s3" "$T/s3.port" "$T/s3.log" </dev/null >/dev/null 2>&1 &
  echo $! > "$T/s3.pid"
  local i
  for i in $(seq 50); do [[ -s "$T/s3.port" ]] && break; sleep 0.1; done
  P="http://127.0.0.1:$(cat "$T/s3.port")" yq -i '.state.config.endpoints.s3 = strenv(P)' "$f"
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  run "$TOOL" deployment apply -n lab/test/kept
  kill "$(cat "$T/s3.pid")" 2>/dev/null || true
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/kept  create  plan     terraform: saved plan (0 to import, 1 to add, 0 to change, 0 to destroy)"* ]]
  # every request the backend made: signed with the state's key, never the provider's
  grep -q ' fake-testlabstatekeyid-0123456789$' "$T/s3.log"
  ! grep -v ' fake-testlabstatekeyid-0123456789$' "$T/s3.log"
  # no value in a file: the profile names a program, the keys reach it as the environment
  run grep -rl -e 'fake-testlab' "$STATE" "$T/lab-repo" "$T/lab"
  [ "$status" -eq 1 ]
  # the program: the keys from its own names; without them, 1 and no value
  run env PIM_STATE_AWS_ACCESS_KEY_ID=AK PIM_STATE_AWS_SECRET_ACCESS_KEY='s"k' "$ANFS_PIM_LIB_HOME/state-credentials"
  [ "$status" -eq 0 ]
  [ "$output" = '{"Version":1,"AccessKeyId":"AK","SecretAccessKey":"s\"k"}' ]
  run env -u PIM_STATE_AWS_ACCESS_KEY_ID "$ANFS_PIM_LIB_HOME/state-credentials"
  [ "$status" -eq 1 ]
}

# --- apply -----------------------------------------------------------------------------------------

@test "apply: the saved plan, in order; a reference's outputs reach the next plan; a sensitive input never in a file" {
  needs_tofu
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  run "$TOOL" deployment apply -n lab/test/origin lab/test/pointer
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/pointer  create  refused  "*"waiting for lab/test/origin.host"* ]]
  # the plan's --json: JSON Lines, a row each, then the summary and the next
  run --separate-stderr "$TOOL" deployment apply -n --json lab/test/origin
  [ "$status" -eq 0 ]
  [ "$(head -1 <<< "$output" | yq -p json -r '.item + " " + .change + " " + .status')" = "lab/test/origin create plan" ]
  [ "$(yq -p json -r 'select(has("next")) | .next' <<< "$output")" = "pim deployment apply lab/test/origin" ]
  # the sensitive input: TF_VAR_secret for the tofu process, never in the tfvars
  [ "$(yq -p json -r 'has("secret")' "$STATE/lab/test/origin/terraform.tfvars.json")" = false ]
  grep -A1 '^variable "secret" {$' "$STATE/lab/test/origin/main.tf" | grep -q 'sensitive = true'
  # no terminal and no -y: the plan, then refused (77, needs a terminal)
  run "$TOOL" deployment apply lab/test/origin
  [ "$status" -eq 77 ]
  run --separate-stderr "$TOOL" deployment apply -y lab/test/origin lab/test/pointer
  [ "$status" -eq 1 ]
  # the plan's rows, then the run's: the same rows, their statuses done or refused
  [[ "${lines[1]}" == "lab/test/origin   create  plan     its saved plan (terraform on lab/here"* ]]
  [ "${lines[3]}" = "THING             CHANGE  STATUS   DETAIL" ]
  [[ "${lines[4]}" == "lab/test/origin   create  done     terraform; outputs: host" ]]
  [[ "${lines[5]}" == "lab/test/pointer  create  refused  no saved plan (waiting): pim deployment apply -n lab/test/pointer" ]]
  [[ "${lines[6]}" == "Applied 1, refused 1, failed 0"* ]]
  [ "$(yq -p json -r '.host.value' "$STATE/lab/test/origin/outputs.json")" = alpha.example.test ]
  [ ! -e "$STATE/lab/test/origin/plan.tfplan" ]
  # planned again: the output is the input; applied once, origin's CHANGE is update
  run "$TOOL" deployment apply -n lab/test/pointer
  [ "$status" -eq 0 ]
  [ "$(yq -p json -r '.to' "$STATE/lab/test/pointer/terraform.tfvars.json")" = alpha.example.test ]
  run "$TOOL" deployment apply -y
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/pointer  create  done     terraform; outputs: points_to"* ]]
  [ "$(yq -p json -r '.points_to.value' "$STATE/lab/test/pointer/outputs.json")" = alpha.example.test ]
  run "$TOOL" deployment apply -n lab/test/origin
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/origin  update  plan     terraform: saved plan"* ]]
  run "$TOOL" deployment list --columns=deployment,status --status=applied
  [ "$output" = $'lab/test/pointer\tapplied' ]
  run grep -rl -e 'fake-testlab' "$STATE" "$T/lab-repo"
  # the state and the saved plan hold a sensitive input's value (state encryption, anfs-2ee4):
  # nothing else does
  [[ -z "$(printf '%s\n' "$output" | grep -v -e '/terraform.tfstate' -e '/plan.tfplan' || true)" ]]
}

@test "apply refuses a plan whose blueprint moved since, or whose reference was applied again" {
  needs_tofu
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  "$TOOL" deployment apply -n lab/test/origin >/dev/null
  echo '# a change' >> "$T/lab/blueprints/origin/terraform/main.tf"
  run "$TOOL" deployment apply -y lab/test/origin
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/origin moved since the plan"*"pim deployment apply -n lab/test/origin"* ]]
  "$TOOL" deployment apply -n lab/test/origin >/dev/null
  "$TOOL" deployment apply -y lab/test/origin >/dev/null
  "$TOOL" deployment apply -n lab/test/pointer >/dev/null
  # origin applied again with another output: pointer's plan is stale
  yq -i '.inputs.name = "beta"' "$T/lab-repo/deployments/origin.yml"
  "$TOOL" deployment apply -n lab/test/origin >/dev/null
  "$TOOL" deployment apply -y lab/test/origin >/dev/null
  run "$TOOL" deployment apply -y lab/test/pointer
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/origin was applied again since the plan: pim deployment apply -n lab/test/pointer"* ]]
}

@test "apply: no saved plan is refused, none at all is nothing to do; a held run lock is 75" {
  run "$TOOL" deployment apply -y lab/test/origin
  [ "$status" -eq 1 ]
  [[ "$output" == *"no saved plan (never planned): pim deployment apply -n lab/test/origin"* ]]
  run "$TOOL" deployment apply -y
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "Nothing to do"* ]]
  [ "${lines[1]}" = "next: pim deployment apply -n" ]
  mkdir -p "$STATE/run.lock"
  sleep 600 </dev/null >/dev/null 2>&1 &
  local pid=$!
  echo "$pid" > "$STATE/run.lock/pid"
  run timeout 60 "$TOOL" deployment apply -n lab/test/origin
  kill "$pid" 2>/dev/null || true
  [ "$status" -eq 75 ]
  [[ "$output" == *"another pim run holds the lock"* ]]
}

@test "apply's plan (each saved plan applied, or refused and why) before the question: nothing changed, no tofu run; no terminal, no -y: 77" {
  needs_tofu
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  run "$TOOL" deployment apply -n lab/test/origin lab/test/pointer
  [ "$status" -eq 1 ]
  # tofu recorded from here: the plan runs none; every file's sum (bats's own stderr files aside)
  snap() { (cd "$T" && find . \( -path ./tofu.calls -o -name 'separate-stderr-*' \) -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum); }
  local calls="$T/tofu.calls" real="$_PIM_TOFU" before
  printf '#!/usr/bin/env bash\necho "tofu $*" >> %q\nexec %q "$@"\n' "$calls" "$real" > "$T/tofu"
  chmod +x "$T/tofu"
  export _PIM_TOFU="$T/tofu"
  : > "$calls"
  before=$(snap)
  run --separate-stderr "$TOOL" deployment apply lab/test/origin lab/test/pointer
  [ "$status" -eq 77 ]
  [ "${lines[0]}" = "THING             CHANGE  STATUS   DETAIL" ]
  [[ "${lines[1]}" == "lab/test/origin   create  plan     its saved plan (terraform on lab/here, tofu apply plan.tfplan), then its outputs recorded"* ]]
  [ "${lines[2]}" = "lab/test/pointer  create  refused  no saved plan (waiting): pim deployment apply -n lab/test/pointer" ]
  [ "${#lines[@]}" -eq 3 ]
  [[ "$stderr" == *"pim deployment apply changes infrastructure; pass -y to confirm without a terminal"* ]]
  [ ! -s "$calls" ]
  [ "$(snap)" = "$before" ]
  # none named: every deployment with a plan
  run --separate-stderr "$TOOL" deployment apply
  [ "$status" -eq 77 ]
  [ "${#lines[@]}" -eq 2 ]
  [[ "${lines[1]}" == "lab/test/origin  create  plan "* ]]
  # --json without -y asks nobody: 77
  run --separate-stderr "$TOOL" deployment apply --json lab/test/origin
  [ "$status" -eq 77 ]
  [ ! -s "$calls" ]
  [ "$(snap)" = "$before" ]
}

# --- destroy ---------------------------------------------------------------------------------------

# lab/test's origin and pointer (pointer refers to origin.host), both applied (the fake resolver)
applied_pair() {
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  "$TOOL" deployment apply -n lab/test/origin >/dev/null
  "$TOOL" deployment apply -y lab/test/origin >/dev/null
  "$TOOL" deployment apply -n lab/test/pointer >/dev/null
  "$TOOL" deployment apply -y lab/test/pointer >/dev/null
  [ -f "$STATE/lab/test/pointer/outputs.json" ]
}
# pim's library, a copy, with destroy.sh's switch <name> set to <value> (the person's other answer)
switch() {
  cp -R "$ANFS_PIM_LIB_HOME" "$T/pimlib"
  sed -i.bak "s/^$1=.*/$1=$2/" "$T/pimlib/destroy.sh"
  grep -q "^$1=$2\$" "$T/pimlib/destroy.sh"
  export ANFS_PIM_LIB_HOME="$T/pimlib"
}
# every file's sum under the state (the logs aside)
state_sums() { (cd "$STATE" && find . -path '*/logs' -prune -o -type f ! -name run.lock -print0 | LC_ALL=C sort -z | xargs -0 shasum); }

@test "destroy -n: what goes, each resource, dependents first; nothing destroyed; never applied: nothing to destroy" {
  needs_tofu
  run "$TOOL" deployment destroy -n lab/test/origin
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/origin  skip    plan     nothing to destroy: it was never applied"* ]]
  [[ "$output" == *"Nothing to destroy; nothing is changed (-n)"* ]]
  applied_pair
  local before
  before=$(state_sums)
  run --separate-stderr "$TOOL" deployment destroy -n lab/test/origin
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "THING                  CHANGE  STATUS   DETAIL" ]
  [[ "${lines[1]}" == "lab/test/pointer       remove  plan     terraform on lab/here: 1 to destroy (tofu apply destroy.tfplan); it refers to lab/test/origin's outputs" ]]
  [ "${lines[2]}" = "  terraform_data.this  remove  plan" ]
  [[ "${lines[3]}" == "lab/test/origin        remove  plan     terraform on lab/here: 1 to destroy (tofu apply destroy.tfplan)" ]]
  [ "${lines[4]}" = "  terraform_data.this  remove  plan" ]
  [[ "${lines[5]}" == "To destroy 2 deployments (2 resources), kept 0; nothing is changed (-n)"* ]]
  [ "${lines[6]}" = "next: pim deployment destroy lab/test/origin" ]
  [ "$(state_sums)" = "$before" ]
  # --json: a row each, the resources under their deployment
  run --separate-stderr "$TOOL" deployment destroy -n --json lab/test/pointer
  [ "$status" -eq 0 ]
  [ "$(head -1 <<< "$output" | yq -p json -r '.item + " " + .change + " " + .status')" = "lab/test/pointer remove plan" ]
  [ "$(sed -n 2p <<< "$output" | yq -p json -r '.item + " " + .parent')" = "terraform_data.this lab/test/pointer" ]
  [ "$(state_sums)" = "$before" ]
}

@test "destroy: the person's confirmation every time: 77 without a terminal, -y only with --confirm <its exact address>, the address typed" {
  needs_tofu
  applied_pair
  local before
  before=$(state_sums)
  run --separate-stderr "$TOOL" deployment destroy lab/test/pointer
  [ "$status" -eq 77 ]
  [[ "${lines[1]}" == "lab/test/pointer       remove  plan "* ]]
  [[ "$stderr" == *"destroying lab/test/pointer: 1 resources needs the person's confirmation: run it at a terminal, or (after the person's go) -y --confirm lab/test/pointer"* ]]
  run "$TOOL" deployment destroy --json lab/test/pointer
  [ "$status" -eq 77 ]
  [ "$(state_sums)" = "$before" ]
  # usage errors, before anything is planned
  run "$TOOL" deployment destroy -y lab/test/pointer
  [ "$status" -eq 64 ]
  [[ "$output" == *"-y destroys only with --confirm lab/test/pointer, its exact address (never a bare -y)"* ]]
  run "$TOOL" deployment destroy -y --confirm pointer lab/test/pointer
  [ "$status" -eq 64 ]
  [[ "$output" == *"--confirm 'pointer' is not lab/test/pointer"* ]]
  run "$TOOL" deployment destroy -y --confirm lab/test/origin lab/test/pointer
  [ "$status" -eq 64 ]
  run "$TOOL" deployment destroy --confirm lab/test/pointer lab/test/pointer
  [ "$status" -eq 64 ]
  [[ "$output" == *"--confirm goes with -y"* ]]
  [ "$(state_sums)" = "$before" ]
  # at a terminal: the address typed; anything else is nothing done
  run bash -c 'printf "y\n" | _ANFS_TEST_TERMINAL=1 "$0" deployment destroy lab/test/pointer' "$TOOL"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Type lab/test/pointer to destroy lab/test/pointer: 1 resources"* ]]
  [[ "$output" == *"'y' is not lab/test/pointer: nothing done"* ]]
  [ "$(state_sums)" = "$before" ]
  [ ! -e "$STATE/lab/test/pointer/destroy.tfplan" ]
  run bash -c 'printf "lab/test/pointer\n" | _ANFS_TEST_TERMINAL=1 "$0" deployment destroy lab/test/pointer' "$TOOL"
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/pointer       remove  done     terraform; its state cleaned (its logs kept)"* ]]
  [ "$(cd "$STATE/lab/test/pointer" && ls -A)" = logs ]
  [ -f "$STATE/lab/test/origin/outputs.json" ]
}

@test "destroy: dependents first, the last first; the state cleaned after; deployment.destroyed each; apply makes it again" {
  needs_tofu
  applied_pair
  export ANFS_EVENT_LOG=on
  run --separate-stderr "$TOOL" deployment destroy -y --confirm lab/test/origin lab/test/origin
  [ "$status" -eq 0 ]
  local run_rows
  run_rows=$(sed -n '/^$/,$p' <<< "$output")
  [[ "$run_rows" == *"lab/test/pointer"*"remove  done"*"lab/test/origin"*"remove  done"* ]]
  [[ "$output" == *"Destroyed 2, kept 0, failed 0"* ]]
  [[ "$output" == *"next: pim deployment apply -n lab/test/origin"* ]]
  [ "$(cd "$STATE/lab/test/origin" && ls -A)" = logs ]
  [ "$(cd "$STATE/lab/test/pointer" && ls -A)" = logs ]
  run "$TOOL" deployment list --columns=deployment,status
  [[ "$output" == $'lab/test/origin\t-\nlab/test/pointer\t-\n'* ]]
  # the events, in the order they were destroyed
  run bash -c 'cat "$0"/anfs/events/*/*.jsonl | yq -p json -N -r "select(.type == \"io.anfs.deployment.destroyed\") | .subject"' "$XDG_STATE_HOME"
  [ "$output" = $'lab/test/pointer\nlab/test/origin' ]
  # its file stays: apply makes it again
  run "$TOOL" deployment apply -n lab/test/origin
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/origin  create  plan "* ]]
}

@test "destroy: a failure leaves pim's state as it was, says how to retry; the ones after it are not destroyed" {
  needs_tofu
  applied_pair
  local real="$_PIM_TOFU" before
  printf '#!/usr/bin/env bash\ncase " $* " in *" apply "*destroy.tfplan*) echo "Error: the provider said no" >&2; exit 1 ;; esac\nexec %q "$@"\n' "$real" > "$T/tofu"
  chmod +x "$T/tofu"
  export _PIM_TOFU="$T/tofu"
  before=$(state_sums)
  run --separate-stderr "$TOOL" deployment destroy -y --confirm lab/test/origin lab/test/origin
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/pointer       remove  failed   tofu destroy failed (log: "*"Error: the provider said no; pim's record and outputs are as they were: pim deployment destroy lab/test/pointer to retry"* ]]
  [[ "$output" == *"lab/test/origin        remove  refused  not destroyed: lab/test/pointer failed first"* ]]
  [[ "$output" == *"next: pim deployment destroy lab/test/pointer"* ]]
  [ "$(state_sums)" = "$before" ]
}

@test "destroy: what holds data is kept (data:, not disposable), listed by the plan and after; --include-data takes it" {
  needs_tofu
  yq -i '.data = {"terraform": {"terraform_data.this": {"description": "The name, kept"}}}' "$T/lab/blueprints/origin/blueprint.yml"
  run "$TOOL" validate lab/origin
  [ "$status" -eq 0 ]
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  "$TOOL" deployment apply -n lab/test/origin >/dev/null
  "$TOOL" deployment apply -y lab/test/origin >/dev/null
  run --separate-stderr "$TOOL" deployment destroy -n lab/test/origin
  [ "$status" -eq 0 ]
  [[ "${lines[1]}" == "lab/test/origin        remove  plan     terraform on lab/here: 0 to destroy, 1 kept: 1 holds data"* ]]
  [ "${lines[2]}" = "  terraform_data.this  keep    plan     holds data: --include-data destroys it" ]
  [[ "$stderr" == *"1 kept: 1 holds data, and may go on costing money"* ]]
  run --separate-stderr "$TOOL" deployment destroy -y --confirm lab/test/origin lab/test/origin
  [ "$status" -eq 0 ]
  [[ "$output" == *"  terraform_data.this  keep    done     holds data: pim deployment destroy --include-data lab/test/origin"* ]]
  [[ "$stderr" == *"kept 1, holding data (they may go on costing money): lab/test/origin: terraform_data.this"* ]]
  [[ "$output" == *"next: pim deployment destroy --include-data lab/test/origin"* ]]
  [ "$(yq -r '.status' "$STATE/lab/test/origin/record.yml")" = kept ]
  [ ! -e "$STATE/lab/test/origin/outputs.json" ]
  [ "$(yq -p json -r '.resources | length' "$STATE/lab/test/origin/terraform.tfstate")" = 1 ]
  run "$TOOL" deployment list --columns=deployment,status --status=kept
  [ "$output" = $'lab/test/origin\tkept' ]
  run "$TOOL" deployment destroy -y --confirm lab/test/origin --include-data lab/test/origin
  [ "$status" -eq 0 ]
  [[ "$output" == *"Destroyed 1, kept 0, failed 0"* ]]
  [ "$(cd "$STATE/lab/test/origin" && ls -A)" = logs ]
  # marked disposable: it goes with the rest
  yq -i '.data.terraform["terraform_data.this"].disposable = true' "$T/lab/blueprints/origin/blueprint.yml"
  "$TOOL" deployment apply -n lab/test/origin >/dev/null
  "$TOOL" deployment apply -y lab/test/origin >/dev/null
  run "$TOOL" deployment destroy -n lab/test/origin
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 to destroy (tofu apply destroy.tfplan)"* ]]
  [[ "$output" != *keep* ]]
}

# A blueprint lab/server: a network, a server on it that holds data (data:; replaced when its name
# changes, gone when on is false) and an address that refers to the server; a deployment
# lab/test/srv of it, planned and applied
server() {
  local b="$T/lab/blueprints/server"
  mkdir -p "$b/terraform"
  cat > "$b/blueprint.yml" <<'YML'
description: "A server that holds data, its network and its address (a test)"
categories: [test]
inputs:
  name: {description: "Its name: a new one replaces it", required: true}
  on: {description: "Whether it stands"}
outputs:
  id: {description: "Its id"}
data:
  terraform:
    terraform_data.server: {description: "The server's disk"}
YML
  cat > "$b/terraform/main.tf" <<'TF'
terraform {
  required_providers {
    terraform = { source = "terraform.io/builtin/terraform" }
  }
}
variable "name" { type = string }
variable "on" {
  type    = bool
  default = true
}
resource "terraform_data" "network" { input = "net" }
resource "terraform_data" "server" {
  count            = var.on ? 1 : 0
  triggers_replace = var.name
  input            = terraform_data.network.output
}
resource "terraform_data" "address" {
  count = var.on ? 1 : 0
  input = terraform_data.server[0].output
}
output "id" { value = var.on ? terraform_data.server[0].id : "" }
TF
  printf 'blueprint: lab/server\ntarget: lab/here\ninputs: {name: a}\n' > "$T/lab-repo/deployments/srv.yml"
  export ANFS_PIM_RESOLVER="$FX/fake-resolver"
  "$TOOL" deployment apply -n lab/test/srv >/dev/null
  "$TOOL" deployment apply -y lab/test/srv >/dev/null
}

@test "data: a plan that would replace or destroy what holds data is refused, no plan saved; disposable, it is planned (anfs-s1y2f)" {
  needs_tofu
  server
  [ "$(yq -r '.status' "$STATE/lab/test/srv/record.yml")" = applied ]
  # a new name replaces the server: refused, as destroy would keep it
  yq -i '.inputs.name = "b"' "$T/lab-repo/deployments/srv.yml"
  run "$TOOL" deployment apply -n lab/test/srv
  [ "$status" -eq 1 ]
  [[ "$output" == *"lab/test/srv  update  failed   it would replace terraform_data.server[0], which holds data (lab/server's data:): no plan saved"* ]]
  [[ "$output" == *"pim deployment destroy --include-data lab/test/srv"* ]]
  [ ! -e "$STATE/lab/test/srv/plan.tfplan" ]
  [ "$(yq -r '.status' "$STATE/lab/test/srv/record.yml")" = failed ]
  # gone from the plan (count 0): refused too
  yq -i '.inputs.name = "a" | .inputs.on = false' "$T/lab-repo/deployments/srv.yml"
  run "$TOOL" deployment apply -n lab/test/srv
  [ "$status" -eq 1 ]
  [[ "$output" == *"it would destroy terraform_data.server[0], which holds data"* ]]
  # what does not touch it is planned
  yq -i 'del(.inputs.on)' "$T/lab-repo/deployments/srv.yml"
  run "$TOOL" deployment apply -n lab/test/srv
  [ "$status" -eq 0 ]
  # marked disposable: it goes with the rest, so a plan may replace it
  yq -i '.inputs.name = "b"' "$T/lab-repo/deployments/srv.yml"
  yq -i '.data.terraform["terraform_data.server"].disposable = true' "$T/lab/blueprints/server/blueprint.yml"
  run "$TOOL" deployment apply -n lab/test/srv
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/srv  update  plan     terraform: saved plan (0 to import, 1 to add, 1 to change, 1 to destroy)"* ]]
}

@test "destroy keeps what holds data and what it depends on, each said for what it is; what refers to it goes (anfs-s1y2f)" {
  needs_tofu
  server
  run --separate-stderr "$TOOL" deployment destroy -n lab/test/srv
  [ "$status" -eq 0 ]
  [[ "${lines[1]}" == "lab/test/srv"*"terraform on lab/here: 1 to destroy, 2 kept: 1 holds data, 1 it depends on"* ]]
  printf '%s\n' "${lines[@]}" | grep -Eq '^  terraform_data\.server\[0\] +keep +plan +holds data: --include-data destroys it$'
  printf '%s\n' "${lines[@]}" | grep -Eq '^  terraform_data\.network +keep +plan +kept: what holds data depends on it$'
  printf '%s\n' "${lines[@]}" | grep -Eq '^  terraform_data\.address\[0\] +remove +plan'
  [[ "$stderr" == *"2 kept: 1 holds data, 1 what holds data depends on, and may go on costing money"* ]]
  run --separate-stderr "$TOOL" deployment destroy -y --confirm lab/test/srv lab/test/srv
  [ "$status" -eq 0 ]
  printf '%s\n' "${lines[@]}" | grep -Eq '^  terraform_data\.server\[0\] +keep +done +holds data: pim deployment destroy --include-data lab/test/srv$'
  printf '%s\n' "${lines[@]}" | grep -Eq '^  terraform_data\.network +keep +done +what holds data depends on: pim deployment destroy --include-data lab/test/srv$'
  [[ "$stderr" == *"kept 2, holding data or what it depends on (they may go on costing money)"* ]]
  [ "$(yq -p json -r '[.resources[].name] | sort | join(",")' "$STATE/lab/test/srv/terraform.tfstate")" = network,server ]
}

@test "blueprint validate: data: an implementation it has, a resource of it, only description and disposable" {
  needs_tofu
  local f="$T/lab/blueprints/origin/blueprint.yml"
  cp "$f" "$T/origin.yml"
  yq -i '.data = {"aws": {"terraform_data.this": {}}}' "$f"
  run "$TOOL" validate lab/origin
  [ "$status" -eq 1 ]
  [[ "$output" == *"data: 'aws' is not one of its implementations"* ]]
  cp "$T/origin.yml" "$f"
  yq -i '.data = {"terraform": {"terraform_data.other": {}}}' "$f"
  run "$TOOL" validate lab/origin
  [ "$status" -eq 1 ]
  [[ "$output" == *"data: 'terraform_data.other' is not a resource of the implementation"* ]]
  cp "$T/origin.yml" "$f"
  yq -i '.data = {"terraform": {"terraform_data.this": {"keep": true}}}' "$f"
  run "$TOOL" validate lab/origin
  [ "$status" -eq 1 ]
  [[ "$output" == *"not a key pim reads: keep (description, disposable)"* ]]
}

@test "destroy, the switches' other answers: dependents refused, naming them (Q1 b); a terminal only (Q2 a)" {
  needs_tofu
  applied_pair
  switch PIM_DESTROY_DEPENDENTS refuse
  run --separate-stderr "$TOOL" deployment destroy -n lab/test/origin
  [ "$status" -eq 1 ]
  [[ "${lines[1]}" == "lab/test/pointer       remove  refused  its input to is lab/test/origin's output: pim deployment destroy lab/test/pointer first" ]]
  [[ "${lines[2]}" == "lab/test/origin        remove  plan     "* ]]
  [[ "$output" == *"Refused 1: nothing is destroyed"* ]]
  run "$TOOL" deployment destroy -y --confirm lab/test/origin lab/test/origin
  [ "$status" -eq 1 ]
  [ -f "$STATE/lab/test/origin/outputs.json" ]
  rm -rf "$T/pimlib"
  export ANFS_PIM_LIB_HOME="$PKG/home/.local/lib/anfs/tools/pim"
  switch PIM_DESTROY_CONFIRM terminal
  run "$TOOL" deployment destroy -y --confirm lab/test/pointer lab/test/pointer
  [ "$status" -eq 64 ]
  [[ "$output" == *"confirmed by a person at a terminal: -y and --confirm are not taken"* ]]
  run --separate-stderr "$TOOL" deployment destroy lab/test/pointer
  [ "$status" -eq 77 ]
  [[ "$stderr" == *"needs the person's confirmation: run it at a terminal" ]]
  # what holds data destroyed like the rest (Q3 a)
  rm -rf "$T/pimlib"
  export ANFS_PIM_LIB_HOME="$PKG/home/.local/lib/anfs/tools/pim"
  switch PIM_DESTROY_DATA destroy
  yq -i '.data = {"terraform": {"terraform_data.this": {}}}' "$T/lab/blueprints/origin/blueprint.yml"
  run "$TOOL" deployment destroy -n lab/test/origin
  [ "$status" -eq 0 ]
  [[ "$output" == *"lab/test/origin        remove  plan     terraform on lab/here: 1 to destroy (tofu apply destroy.tfplan)"* ]]
  [[ "$output" != *keep* ]]
}

# --- the implementations ---------------------------------------------------------------------------

@test "every implementation: tofu init and tofu validate pass, and its tofu test suite (the OpenTofu registry)" {
  needs_tofu
  local d n=0 suites=0
  for d in "$SRC"/blueprints/*/*/; do
    compgen -G "$d*.tf" >/dev/null || continue
    rm -rf "$T/v" && mkdir -p "$T/v" && cp "$d"*.tf "$T/v/"
    [[ ! -d "${d}tests" ]] || cp -R "${d}tests" "$T/v/"
    run "$_PIM_TOFU" -chdir="$T/v" init -backend=false -input=false -no-color
    [ "$status" -eq 0 ] || { echo "$d: $output"; return 1; }
    run "$_PIM_TOFU" -chdir="$T/v" validate -no-color
    [ "$status" -eq 0 ] || { echo "$d: $output"; return 1; }
    # the contract's suite, on the mock provider: nothing reaches the provider's service
    if [[ -d "$T/v/tests" ]]; then
      run "$_PIM_TOFU" -chdir="$T/v" test -no-color
      [ "$status" -eq 0 ] || { echo "$d: $output"; return 1; }
      suites=$((suites + 1))
    fi
    n=$((n + 1))
  done
  [ "$n" -eq 5 ]
  [ "$suites" -eq 1 ]
}

@test "completion: <org>/<name> from sources/<org>/<source>/blueprints and targets, and the name; never the source's label" {
  printf '  c: {resolve: auto, sources: {extra: {origin: "/nowhere"}}}\n' >> "$XDG_CONFIG_HOME/anfs/machine.yml"
  local s="$XDG_DATA_HOME/anfs/sources/c/extra"
  mkdir -p "$s/blueprints/cdbp" "$s/targets/cdtg"
  printf 'description: test\n' > "$s/blueprints/cdbp/blueprint.yml"
  printf 'description: test\n' > "$s/targets/cdtg/target.yml"
  run "$TOOL" __complete blueprint show ''
  [ "$status" -eq 0 ]
  [[ $'\n'"$output"$'\n' == *$'\n'cdbp$'\n'c/cdbp$'\n'* ]]
  [[ "$output" != *extra* ]]
  run "$TOOL" __complete target show ''
  [[ $'\n'"$output"$'\n' == *$'\n'cdtg$'\n'c/cdtg$'\n'* ]]
}

@test "blueprint path and target path: the directories; cd through the shell function" {
  run "$TOOL" blueprint path anfs/dns-zone
  [ "$status" -eq 0 ]
  [ "$(cd -P "$output" && pwd -P)" = "$(cd -P "$SRC/blueprints/dns-zone" && pwd -P)" ]
  run "$TOOL" target path lgat/cloudflare
  [ "$status" -eq 0 ]
  [ -f "$output/target.yml" ]
  run "$TOOL" path anfs/nothing
  [ "$status" -eq 1 ]
  # the shell function: core's shell init reads pim's cd's from its __schema (anfs_complete) and
  # _anfs_cd (sh/10-lib/anfs.sh) asks pim <group> path
  local sh="$ANFS_LIB/../../../packages/core/home/.config/sh/10-lib/anfs.sh"
  [[ -f "$sh" ]] || sh="$(dirname "$ANFS_LIB")/../../packages/core/home/.config/sh/10-lib/anfs.sh"
  [[ -f "$sh" ]] || skip "anfs/core's shell library is not beside $ANFS_LIB"
  run "$TOOL" cd anfs/dns-zone
  [ "$status" -eq 69 ]
  [[ "$output" == *'cd "$(pim path anfs/dns-zone)"'* ]]
  run bash -c "PATH='$PKG/home/.local/bin':\$PATH ANFS_PACKAGE_ROOT='$PKG/home' ANFS_CLI_SHELL=bash _ANFS_SHELL_LIB='$ANFS_LIB' XDG_CACHE_HOME='$BATS_TEST_TMPDIR/cache'
    . '${sh%/*}/anfs-shell.sh'; . '$sh'; . '$PKG/home/.config/sh/20-tools/pim.sh'
    pim blueprint cd anfs/dns-zone && pwd -P; pim cd anfs/dns-zone && pwd -P; pim target cd lgat/cloudflare && test -f target.yml && echo target-ok"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "$(cd -P "$SRC/blueprints/dns-zone" && pwd -P)" ]
  [ "${lines[1]}" = "${lines[0]}" ]
  [ "${lines[2]}" = target-ok ]
}
