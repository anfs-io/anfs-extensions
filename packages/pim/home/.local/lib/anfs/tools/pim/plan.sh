#!/usr/bin/env bash
# pim deployment apply -n (the plan) and pim deployment apply (anfs-mnbg): a deployment is its
# blueprint's implementation, picked by its target's provider (implementation: overrides), applied
# with its inputs as the tfvars.
#
# Each deployment has a folder of its own, its state and its runs
# (~/.local/state/anfs/tools/pim/<org>/<space path>/<name>/, the folder rule):
#   main.tf                  the root module pim writes: the provider block from the target, the
#                            blueprint's module by its local path (read in place), its outputs
#   terraform.tfvars.json    the inputs: the target's, then the deployment's; references
#                            (site.origin) and relative paths resolved; a sensitive one never here
#                            (TF_VAR_<name>, to the tofu process alone), nor one whose reference
#                            has no output yet (the deployment waits; no placeholder)
#   record.yml               what was planned: status, blueprint, its commit and fingerprint, the
#                            implementation, the target, the references and what they were, the
#                            sensitive inputs' references (secrets:, never a value: destroy's)
#   plan.tfplan              the saved plan, applied as it is, once
#   terraform.tfstate        its state, when its target keeps none elsewhere (local); a target's
#                            state: (s3) is the backend written into main.tf, key
#                            <org>/<space path>/<name>/terraform.tfstate, and no state here
#   aws-state.config         a target whose state: has credentials: the backend's profile
#                            (pim-state), a credential_process (state-credentials, beside this
#                            file) that prints them from PIM_STATE_<NAME>; no secret in it
#   outputs.json             after apply: tofu output -json, which a dependent's references read
#   logs/<stamp>-<action>.log  every tofu run's output (masked)
#
#   pim_order <address>...       the deployments asked for and their order into PIM_ORDER: a
#                                dependency (a reference) before what refers to it; 1 with PIM_ERR
#                                (a cycle, a reference to nothing)
#   pim_plan_one <address>       plan one: PIM_RESULT (planned; validated: no credentials; waiting:
#                                a reference's deployment has no outputs yet; failed), PIM_DETAIL
#   pim_apply_ready <address>    whether its saved plan may be applied (the run's plan), nothing changed
#   pim_apply_one <address>      apply its saved plan: PIM_RESULT (applied, refused, failed), PIM_DETAIL
#   pim_root_module              the root module, on stdout (pim_plan_one's variables): its
#                                imports: an import block each (anfs-cifms)
#   pim_plan_changes <dir> <log> [<data address>...]  what the saved plan does: "<import> <add>
#                                <change> <destroy>" into PIM_CHANGES; 1 when it would replace what
#                                it imports (PIM_REPLACED), or replace or destroy what holds data (a
#                                data: address, not disposable: PIM_DATA_LOST, "<address> <replace|
#                                destroy>" each): what destroy keeps, a plan never takes (anfs-s1y2f)

# A reference: <deployment>.<output>, <deployment> a name of the same space or an address
PIM_REF_RE='^(([a-z0-9][a-z0-9_-]*/)*[a-z0-9][a-z0-9_-]*)\.([A-Za-z_][A-Za-z0-9_-]*)$'

# The references of the deployment just read (PIM_D_*): "<input>\t<address>\t<output>" per input
# whose whole value is one (a string <name>.<output> naming a deployment; anything else is a value)
_pim_refs() {
  local key val dep
  while IFS=$'\t' read -r key val; do
    [[ -n "$key" && "$val" =~ $PIM_REF_RE ]] || continue
    dep="${BASH_REMATCH[1]}"
    [[ "$dep" == */* ]] || dep="$PIM_D_SPACE/$dep"
    [[ $'\n'"$_PIM_DEPLOYMENTS"$'\n' == *$'\n'"$dep"$'\t'* ]] || continue
    printf '%s\t%s\t%s\n' "$key" "$dep" "${BASH_REMATCH[3]}"
  done < <(yq -p json -r 'to_entries[] | select(.value | type == "!!str") | .key + "	" + .value' <<< "$PIM_D_INPUTS")
}

pim_order() {
  PIM_ORDER=() PIM_ERR=""
  declare -gA _PIM_DONE=() _PIM_ON=()
  local a
  pim_deployments_load
  for a in "$@"; do _pim_visit "$a" || return 1; done
}

_pim_visit() {
  local a="$1" key dep out
  [[ -z "${_PIM_DONE[$a]:-}" ]] || return 0
  [[ -z "${_PIM_ON[$a]:-}" ]] || { PIM_ERR="a cycle of references through $a"; return 1; }
  _PIM_ON[$a]=1
  pim_deployment "$a" || return 1
  local -a deps=()
  while IFS=$'\t' read -r key dep out; do [[ -z "$key" ]] || deps+=("$dep"); done < <(_pim_refs)
  for dep in "${deps[@]}"; do _pim_visit "$dep" || return 1; done
  unset "_PIM_ON[$a]"
  _PIM_DONE[$a]=1
  PIM_ORDER+=("$a")
}

# The fingerprint of a blueprint as an implementation reads it: blueprint.yml and the
# implementation's files (not .terraform), into REPLY
_pim_fingerprint() {
  local dir="$1" impl="$2" f list
  list=$(mktemp "${TMPDIR:-/tmp}/pim-fp.XXXXXX")
  while IFS= read -r f; do
    anfs_sha256 "$f"
    printf '%s  %s\n' "$REPLY" "${f#"$dir"/}"
  done < <({ echo "$dir/blueprint.yml"; find "$dir/$impl" -type f -not -path '*/.terraform/*' -not -name '.terraform.lock.hcl'; } | LC_ALL=C sort) > "$list"
  anfs_sha256 "$list"
  rm -f "$list"
}

# A value (JSON) as HCL: JSON is HCL's syntax for values, but for its templates (${, %{)
_pim_hcl_value() {
  local v="$1"
  v="${v//'${'/'$${'}" v="${v//'%{'/'%%{'}"
  printf '%s' "$v"
}

# A deployment's key in its target's remote state: <org>/<space path>/<name>/terraform.tfstate
pim_state_key() { printf '%s/terraform.tfstate' "$1"; }

# Where the deployment just read keeps its state, its target read (PIM_T_*), into REPLY: local, or
# "<backend> <bucket>/<key>"
pim_backend_word() {
  REPLY=local
  [[ -n "$PIM_T_BACKEND" ]] || return 0
  REPLY="$PIM_T_BACKEND $(yq -p json -r '.bucket // ""' <<< "$PIM_T_STATE_CONFIG")/$(pim_state_key "$1")"
}

# The target's credentials and its state's, "<NAME> <ref>" pairs appended to the array named $1:
# the state's under names of their own (PIM_STATE_<NAME>, read by the backend's profile alone), so
# an AWS provider's AWS_ACCESS_KEY_ID and its state's (another account, R2) never meet
_pim_cred_pairs() {
  local -n _pairs="$1"
  local f
  for f in "${PIM_T_CREDS[@]}"; do _pairs+=("$f" "${PIM_T_REFS[$f]}"); done
  for f in "${PIM_T_STATE_CREDS[@]}"; do _pairs+=("PIM_STATE_$f" "${PIM_T_STATE_REFS[$f]}"); done
}

# The backend's profile for its credentials (pim_root_module's), and the program it runs
PIM_STATE_PROFILE=pim-state PIM_STATE_CONFIG_FILE=aws-state.config
_PIM_STATE_HELPER="$(cd -- "${BASH_SOURCE[0]%/*}" && pwd)/state-credentials"

# The run folder's aws-state.config, when the target's state has credentials (else none): the
# profile, its credential_process; never a value
_pim_state_config() {
  local st="$1"
  if [[ ${#PIM_T_STATE_CREDS[@]} -eq 0 ]]; then rm -f "$st/$PIM_STATE_CONFIG_FILE"; return 0; fi
  {
    printf '# Written by pim for %s: the state backend'"'"'s credentials, printed by pim from its own run (never a value here)
' "$PIM_D_ADDR"
    printf '[profile %s]
credential_process = '"'"'%s'"'"'
' "$PIM_STATE_PROFILE" "$_PIM_STATE_HELPER"
  } > "$st/$PIM_STATE_CONFIG_FILE"
}

pim_root_module() {
  local name src ver k v out sens
  printf '# Written by pim deployment apply -n for %s: not edited by hand (the next plan writes it again).\n' "$PIM_D_ADDR"
  printf '# blueprint %s (%s, commit %s), implementation %s; target %s\n\n' \
    "$_PIM_B_ID" "$_PIM_B_SRC" "${_PIM_B_REF:-none}" "$_PIM_IMPL" "$PIM_T_ID"
  printf 'terraform {\n  required_providers {\n'
  while IFS=$'\t' read -r name src ver; do
    [[ -n "$name" ]] || continue
    printf '    %s = {\n      source  = "%s"\n' "$name" "$src"
    [[ -z "$ver" ]] || printf '      version = "%s"\n' "$ver"
    printf '    }\n'
  done < <(pim_hcl_provider_rows)
  printf '  }\n'
  if [[ -n "$PIM_T_BACKEND" ]]; then
    printf '\n  # from the target %s (its state:); its credentials reach tofu as the environment\n' "$PIM_T_ID"
    printf '  backend "%s" {\n' "$PIM_T_BACKEND"
    while IFS=$'\t' read -r k v; do
      [[ -n "$k" ]] || continue
      printf '    %s = %s\n' "$k" "$(_pim_hcl_value "$v")"
    done < <(yq -p json -r 'to_entries[] | .key + "	" + (.value | to_json(0))' <<< "$PIM_T_STATE_CONFIG")
    if [[ ${#PIM_T_STATE_CREDS[@]} -gt 0 ]]; then
      printf '    # its credentials: the profile in %s (in the run folder), never the provider'"'"'s\n' "$PIM_STATE_CONFIG_FILE"
      printf '    profile = "%s"\n    shared_config_files = ["%s"]\n' "$PIM_STATE_PROFILE" "$PIM_STATE_CONFIG_FILE"
    fi
    printf '    key = "%s"\n  }\n' "$(pim_state_key "$PIM_D_ADDR")"
  fi
  printf '}\n\n'
  printf '# from the target %s (its config:); its credentials reach tofu as the environment\n' "$PIM_T_ID"
  printf 'provider "%s" {\n' "$PIM_T_PROVIDER"
  while IFS=$'\t' read -r k v; do
    [[ -n "$k" ]] || continue
    printf '  %s = %s\n' "$k" "$(_pim_hcl_value "$v")"
  done < <(yq -p json -r 'to_entries[] | .key + "	" + (.value | to_json(0))' <<< "$PIM_T_CONFIG")
  printf '}\n'
  for k in "${_PIM_VARS[@]}"; do
    printf '\nvariable "%s" {' "$k"
    if [[ -n "${_PIM_SENSITIVE[$k]:-}" ]]; then printf '\n  sensitive = true\n}\n'; else printf '}\n'; fi
  done
  printf '\nmodule "%s" {\n  source = "%s"\n' "$_PIM_B_NAME" "$_PIM_B_REL"
  for k in "${_PIM_VARS[@]}"; do printf '  %s = var.%s\n' "$k" "$k"; done
  printf '}\n'
  while IFS=$'\t' read -r out sens; do
    [[ -n "$out" ]] || continue
    printf '\noutput "%s" {\n  value = module.%s.%s\n' "$out" "$_PIM_B_NAME" "$out"
    [[ "$sens" != true ]] || printf '  sensitive = true\n'
    printf '}\n'
  done < <(pim_hcl_outputs)
  # what exists, adopted (the deployment's imports:): once in the state, tofu takes it as done
  while IFS=$'\t' read -r k v; do
    [[ -n "$k" ]] || continue
    printf '\nimport {\n  to = module.%s.%s\n  id = %s\n}\n' "$_PIM_B_NAME" "$k" "$(_pim_hcl_value "$v")"
  done < <(yq -p json -r 'to_entries[] | .key + "	" + (.value | to_json(0))' <<< "$PIM_D_IMPORTS")
}

pim_plan_changes() {
  local st="$1" log="$2" out e kind addr bare r
  shift 2
  PIM_CHANGES="" PIM_REPLACED=() PIM_DATA_LOST=()
  pim_tofu_words
  printf '\n$ tofu show -json plan.tfplan  # %s (read in a pipe, never written)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$log"
  # the plan's JSON holds the variables' values: read in this pipe alone, never kept
  out=$( (for e in "${PIM_ENV[@]}"; do export "${e%%=*}=${e#*=}"; done
          TF_IN_AUTOMATION=1 "${TOFU[@]}" -chdir="$st" show -json -no-color plan.tfplan) 2>> "$log" |
    yq -p json -oy -r '[.resource_changes // [] | .[] | select(.mode == "managed")] as $r | (
      (([$r[] | select(.change.importing != null)] | length | tostring) + " " +
       ([$r[] | select(.change.actions | any_c(. == "create"))] | length | tostring) + " " +
       ([$r[] | select((.change.actions | join(",")) == "update")] | length | tostring) + " " +
       ([$r[] | select(.change.actions | any_c(. == "delete"))] | length | tostring)),
      ($r[] | select(.change.actions | any_c(. == "delete")) |
        (if .change.importing != null then "import" elif (.change.actions | any_c(. == "create")) then "replace" else "destroy" end) + " " + .address))') || return 2
  PIM_CHANGES="${out%%$'\n'*}"
  [[ "$PIM_CHANGES" =~ ^[0-9]+\ [0-9]+\ [0-9]+\ [0-9]+$ ]] || { PIM_CHANGES=""; return 2; }
  [[ "$out" == *$'\n'* ]] || return 0
  while read -r kind addr; do
    [[ -n "$addr" ]] || continue
    if [[ "$kind" == import ]]; then PIM_REPLACED+=("$addr"); continue; fi
    # a data: address names every instance of it (aws_instance.this, aws_instance.this[0])
    bare="${addr#module."$_PIM_B_NAME".}"
    for r in "$@"; do
      [[ "$bare" == "$r" || "$bare" == "${r}["* ]] || continue
      PIM_DATA_LOST+=("$bare $kind")
      break
    done
  done <<< "${out#*$'\n'}"
  [[ ${#PIM_REPLACED[@]} -eq 0 && ${#PIM_DATA_LOST[@]} -eq 0 ]]
}

# PIM_CHANGES in words, into REPLY
_pim_changes_words() {
  local -a n=()
  read -r -a n <<< "$PIM_CHANGES"
  REPLY="${n[0]} to import, ${n[1]} to add, ${n[2]} to change, ${n[3]} to destroy"
}

# A deployment's run log for <action>, into REPLY
_pim_log() { REPLY="$1/logs/$(date -u +%Y%m%dT%H%M%SZ)-$2.log"; }

# Fail the deployment being planned or applied: PIM_RESULT failed, the reason in PIM_DETAIL
_pim_fail() { PIM_RESULT=failed PIM_DETAIL="$1"; return 1; }

pim_plan_one() {
  local addr="$1" key val dep out impl d rel f req sens v
  PIM_RESULT="" PIM_DETAIL=""
  pim_deployment "$addr" || _pim_fail "$PIM_ERR" || return 1
  pim_find blueprints "$PIM_D_BLUEPRINT" || _pim_fail "$PIM_ERR" || return 1
  _PIM_B_ID="$PIM_ID" _PIM_B_DIR="$PIM_DIR" _PIM_B_SRC="$PIM_SRC" _PIM_B_NAME="${PIM_ID##*/}"
  pim_contract "$_PIM_B_DIR" || _pim_fail "$_PIM_B_ID: $PIM_ERR" || return 1
  pim_target "$PIM_D_TARGET" || _pim_fail "$PIM_ERR" || return 1
  impl="$PIM_D_IMPL"
  [[ -n "$impl" ]] || impl="$PIM_T_PROVIDER"
  _PIM_IMPL="$impl"
  if [[ ! " $(pim_impls "$_PIM_B_DIR" | tr '\n' ' ') " == *" $impl "* ]]; then
    _pim_fail "$_PIM_B_ID has no implementation for $impl (it has: $(pim_impls "$_PIM_B_DIR" | paste -sd, - | sed 's/,/, /g'))"
    return 1
  fi
  d="$_PIM_B_DIR/$impl"
  pim_hcl "$d" || _pim_fail "$_PIM_B_ID/$impl: $PIM_ERR" || return 1
  [[ " $(pim_hcl_providers | tr '\n' ' ') " == *" $PIM_T_PROVIDER "* ]] ||
    _pim_fail "the target $PIM_T_ID is $PIM_T_PROVIDER, which $_PIM_B_ID's $impl implementation does not use" || return 1

  # the implementation's variables, and which have no default or are sensitive
  local -A vreq=() vsens=()
  while IFS=$'\t' read -r key req sens; do
    [[ -n "$key" ]] || continue
    vreq[$key]="$req" vsens[$key]="$sens"
  done < <(pim_hcl_vars)

  # the inputs: the target's (those the implementation has), then the deployment's
  local tfvars='{}'
  local -a refs_rec=() pending=() secret_refs=()
  declare -gA _PIM_SENSITIVE=() _PIM_WAITING=()
  _PIM_VARS=()
  while IFS=$'\t' read -r key val; do
    [[ -n "$key" && -n "${vreq[$key]+x}" ]] || continue
    tfvars=$(K="$key" V="$val" yq -p json -o json -I0 '.[strenv(K)] = (strenv(V) | from_json)' <<< "$tfvars")
  done < <(yq -p json -r 'to_entries[] | .key + "	" + (.value | to_json(0))' <<< "$PIM_T_INPUTS")
  while IFS=$'\t' read -r key val; do
    [[ -n "$key" ]] || continue
    [[ -n "${vreq[$key]+x}" ]] || _pim_fail "input '$key' is not a variable of $_PIM_B_ID's $impl implementation" || return 1
    tfvars=$(K="$key" V="$val" yq -p json -o json -I0 '.[strenv(K)] = (strenv(V) | from_json)' <<< "$tfvars")
  done < <(yq -p json -r 'to_entries[] | .key + "	" + (.value | to_json(0))' <<< "$PIM_D_INPUTS")

  # references: a dependency's output, once applied. Until then no placeholder: the input is left
  # out of the tfvars, the root module still written and validated, and the deployment waits
  # (nothing planned) until the dependency is applied
  while IFS=$'\t' read -r key dep out; do
    [[ -n "$key" ]] || continue
    local dstate="$ANFS_PIM_STATE_HOME/$dep" dval fp=""
    if [[ -f "$dstate/outputs.json" ]]; then
      O="$out" yq -p json -oy -e 'has(strenv(O))' "$dstate/outputs.json" >/dev/null 2>&1 ||
        _pim_fail "input '$key': $dep has no output '$out' (its last apply's outputs: $(yq -p json -oy -r 'keys | join(", ")' "$dstate/outputs.json"))" || return 1
      anfs_sha256 "$dstate/outputs.json"; fp="$REPLY"
      if [[ "$(O="$out" yq -p json -oy -r '.[strenv(O)].sensitive // false' "$dstate/outputs.json")" == true ]]; then
        _PIM_SENSITIVE[$key]=1
        secret_refs+=("$key" "$dep.$out")
        tfvars=$(K="$key" yq -p json -o json -I0 'del(.[strenv(K)])' <<< "$tfvars")
      else
        dval=$(O="$out" yq -p json -o json -I0 '.[strenv(O)].value' "$dstate/outputs.json")
        tfvars=$(K="$key" V="$dval" yq -p json -o json -I0 '.[strenv(K)] = (strenv(V) | from_json)' <<< "$tfvars")
      fi
    else
      pending+=("$dep.$out")
      _PIM_WAITING[$key]=1
      tfvars=$(K="$key" yq -p json -o json -I0 'del(.[strenv(K)])' <<< "$tfvars")
    fi
    refs_rec+=("$key"$'\t'"$dep.$out"$'\t'"$fp")
  done < <(_pim_refs)

  # paths: a contract input marked path, relative to the deployment's file
  for key in "${!PIM_C_PATH[@]}"; do
    v=$(K="$key" yq -p json -r '.[strenv(K)] // ""' <<< "$tfvars")
    [[ -n "$v" ]] || continue
    [[ "$v" == /* ]] || v="${PIM_D_FILE%/*}/$v"
    [[ -d "$v" ]] || _pim_fail "input '$key': $(anfs_display "$v") is not a directory" || return 1
    v=$(cd -P -- "$v" && pwd -P)
    tfvars=$(K="$key" V="$v" yq -p json -o json -I0 '.[strenv(K)] = strenv(V)' <<< "$tfvars")
  done

  # sensitive inputs: the deployment gives a reference, resolved for the tofu process alone
  for key in "${!vsens[@]}"; do
    [[ "${vsens[$key]}" == true || -n "${PIM_C_SENS[$key]:-}" ]] || continue
    v=$(K="$key" yq -p json -r '.[strenv(K)] // ""' <<< "$tfvars")
    [[ -n "$v" ]] || continue
    _PIM_SENSITIVE[$key]=1
    secret_refs+=("$key" "$v")
    tfvars=$(K="$key" yq -p json -o json -I0 'del(.[strenv(K)])' <<< "$tfvars")
  done

  # every variable with no default has a value
  for key in "${!vreq[@]}"; do
    [[ "${vreq[$key]}" == true ]] || continue
    [[ -z "${_PIM_SENSITIVE[$key]:-}" && -z "${_PIM_WAITING[$key]:-}" ]] || continue
    K="$key" yq -p json -e 'has(strenv(K))' <<< "$tfvars" >/dev/null 2>&1 ||
      _pim_fail "input '$key' has no value: $_PIM_B_ID's $impl implementation needs it (the deployment's inputs, or its target's)" || return 1
  done
  mapfile -t _PIM_VARS < <({ yq -p json -r 'keys | .[]' <<< "$tfvars"; for key in "${!_PIM_SENSITIVE[@]}" "${!_PIM_WAITING[@]}"; do echo "$key"; done; } | LC_ALL=C sort -u)

  # the run folder
  local st="$PIM_D_STATE"
  mkdir -p "$st/logs"
  chmod 700 "$st"
  # a state kept here, and a target that keeps it elsewhere: pim never moves state
  if [[ -n "$PIM_T_BACKEND" && -s "$st/terraform.tfstate" ]]; then
    _pim_fail "its state is local ($(anfs_display "$st/terraform.tfstate")) and its target $PIM_T_ID keeps state in $PIM_T_BACKEND: pim never moves state (tofu init -migrate-state there, by hand)"
    return 1
  fi
  _PIM_B_REF=$(anfs_res_ref "$_PIM_B_DIR")
  _pim_fingerprint "$_PIM_B_DIR" "$impl"; local fprint="$REPLY"
  # the module's path from the run folder, as the paths are spelled (a source is a link)
  rel=$(cd -- "$st" && pwd)
  _PIM_B_REL=$(anfs_relpath "$rel" "$(cd -- "$d" && pwd)")
  [[ "$_PIM_B_REL" == ../* || "$_PIM_B_REL" == ./* ]] || _PIM_B_REL="./$_PIM_B_REL"
  pim_root_module > "$st/main.tf.new" && mv "$st/main.tf.new" "$st/main.tf"
  _pim_state_config "$st"
  yq -p json -o json '.' <<< "$tfvars" > "$st/terraform.tfvars.json.new" && mv "$st/terraform.tfvars.json.new" "$st/terraform.tfvars.json"
  rm -f "$st/plan.tfplan"
  _PIM_SECRETS_REC=("${secret_refs[@]}")
  _pim_record "$st" planning "$fprint" "${pending[*]:-}" "${refs_rec[@]}"

  # init and validate: no credentials needed (a remote backend is not reached: -backend=false)
  local log
  local -a init=(init -input=false)
  [[ -z "$PIM_T_BACKEND" ]] || init+=(-backend=false)
  PIM_ENV=()
  _pim_log "$st" plan; log="$REPLY"
  if ! pim_tofu "$st" "$log" "${init[@]}"; then
    _pim_status "$st" failed; _pim_fail "tofu init failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}"; return 1
  fi
  if ! pim_tofu "$st" "$log" validate; then
    _pim_status "$st" failed; _pim_fail "tofu validate failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}"; return 1
  fi

  # a reference with no output yet: waiting, not planned
  if [[ ${#pending[@]} -gt 0 ]]; then
    _pim_status "$st" waiting
    PIM_RESULT=waiting
    PIM_DETAIL="$impl: root module and tfvars written, tofu init and validate passed; waiting for ${pending[*]} (apply it, then pim deployment apply -n $addr)"
    return 0
  fi

  # the target's credentials, its state's and the sensitive inputs, for the plan
  local -a pairs=()
  _pim_cred_pairs pairs
  local i
  for (( i = 0; i < ${#secret_refs[@]}; i += 2 )); do
    key="${secret_refs[$i]}" v="${secret_refs[$((i + 1))]}"
    if [[ "$v" =~ $PIM_REF_RE && -f "$ANFS_PIM_STATE_HOME/${v%.*}/outputs.json" ]]; then
      continue  # a dependency's sensitive output: read below, never resolved
    fi
    pairs+=("TF_VAR_$key" "$v")
  done
  if ! pim_resolve "${pairs[@]}"; then
    _pim_status "$st" validated
    PIM_RESULT=validated
    PIM_DETAIL="$impl: root module and tfvars written, tofu init and validate passed; stopped before planning: ${PIM_UNRESOLVED[*]} did not resolve ($PIM_WHY)"
    PIM_ENV=()
    return 0
  fi
  _pim_dep_secrets "${secret_refs[@]}"
  # a remote backend: init again, with it (its credentials resolved); a backend changed since is
  # tofu's refusal (never -reconfigure: a fresh state would plan everything as new)
  if [[ -n "$PIM_T_BACKEND" ]] && ! pim_tofu "$st" "$log" init -input=false; then
    PIM_ENV=()
    _pim_status "$st" failed; _pim_fail "tofu init with the $PIM_T_BACKEND backend failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}"; return 1
  fi
  if ! pim_tofu "$st" "$log" plan -input=false -out=plan.tfplan; then
    PIM_ENV=()
    _pim_status "$st" failed; _pim_fail "tofu plan failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}"; return 1
  fi
  # what it does: a resource it imports is never replaced (a live one destroyed, made again), nor
  # one that holds data (its blueprint's data:, not disposable: what destroy keeps) replaced or
  # destroyed
  local rc=0
  # shellcheck disable=SC2086
  pim_plan_changes "$st" "$log" ${PIM_C_DATA[$impl]:-} || rc=$?
  PIM_ENV=()
  if (( rc == 1 )) && [[ ${#PIM_REPLACED[@]} -gt 0 ]]; then
    rm -f "$st/plan.tfplan"
    _pim_status "$st" failed
    _pim_fail "it would replace ${PIM_REPLACED[*]#module.$_PIM_B_NAME.}, which it imports (a live resource destroyed and made again): no plan saved; its inputs differ from what exists"
    return 1
  fi
  if (( rc == 1 )); then
    rm -f "$st/plan.tfplan"
    _pim_status "$st" failed
    local lost="" w
    for w in "${PIM_DATA_LOST[@]}"; do lost+="${lost:+, }${w##* } ${w% *}"; done
    _pim_fail "it would $lost, which holds data ($_PIM_B_ID's data:): no plan saved; its data would be lost. Change what forces it (ignore_changes), mark it disposable, or take it down first (pim deployment destroy --include-data $addr)"
    return 1
  fi
  if (( rc != 0 )); then
    rm -f "$st/plan.tfplan"
    _pim_status "$st" failed; _pim_fail "tofu show could not read the saved plan (log: $(anfs_display "$log"))"; return 1
  fi
  C="$PIM_CHANGES" yq -i '.changes = (strenv(C) | split(" ") | {"import": (.[0] | to_number), "add": (.[1] | to_number), "change": (.[2] | to_number), "destroy": (.[3] | to_number)})' "$st/record.yml"
  _pim_status "$st" planned
  PIM_RESULT=planned
  _pim_changes_words
  PIM_DETAIL="$impl: saved plan ($REPLY)"
}

# A dependency's sensitive output into PIM_ENV as TF_VAR_<input> (from its outputs.json, 0600)
_pim_dep_secrets() {
  local key v val
  while [[ $# -ge 2 ]]; do
    key="$1" v="$2"
    shift 2
    [[ "$v" =~ $PIM_REF_RE && -f "$ANFS_PIM_STATE_HOME/${v%.*}/outputs.json" ]] || continue
    val=$(O="${v##*.}" yq -p json -oy -r '.[strenv(O)].value' "$ANFS_PIM_STATE_HOME/${v%.*}/outputs.json")
    PIM_ENV+=("TF_VAR_$key=$val")
  done
  val=""
}

# record.yml: <status> <fingerprint> <pending (space-separated)> then "<input>\t<ref>\t<outputs fp>"...
_pim_record() {
  local st="$1" status="$2" fp="$3" pending="$4" r
  shift 4
  {
    printf '# pim'"'"'s record of %s'"'"'s last plan (pim deployment apply -n writes it; pim deployment apply reads it)\n' "$PIM_D_ADDR"
    printf 'deployment: %s\nstatus: %s\nfile: %s\n' "$PIM_D_ADDR" "$status" "$PIM_D_FILE"
    printf 'blueprint: %s\nsource: %s\ncommit: %s\nfingerprint: %s\n' "$_PIM_B_ID" "$_PIM_B_SRC" "${_PIM_B_REF:-null}" "$fp"
    pim_backend_word "$PIM_D_ADDR"
    printf 'implementation: %s\ntarget: %s\nbackend: %s\nplanned_at: %s\n' "$_PIM_IMPL" "$PIM_T_ID" "$REPLY" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'waiting_for: [%s]\n' "${pending// /, }"
    if [[ $# -eq 0 ]]; then printf 'references: []\n'; else printf 'references:\n'; fi
    local a b c
    for r in "$@"; do
      IFS=$'\t' read -r a b c <<< "$r"
      printf '  - {input: %s, from: %s, outputs: %s}\n' "$a" "$b" "${c:-null}"
    done
    # the sensitive inputs' references (never a value): what destroy resolves again
    if [[ ${#_PIM_SECRETS_REC[@]} -eq 0 ]]; then printf 'secrets: []\n'; else printf 'secrets:\n'; fi
    for (( a = 0; a < ${#_PIM_SECRETS_REC[@]}; a += 2 )); do
      printf '  - {input: %s, from: "%s"}\n' "${_PIM_SECRETS_REC[$a]}" "${_PIM_SECRETS_REC[$((a + 1))]}"
    done
  } > "$st/record.yml.new"
  mv "$st/record.yml.new" "$st/record.yml"
}

_PIM_SECRETS_REC=()
_pim_status() { S="$2" yq -i '.status = strenv(S)' "$1/record.yml"; }

# Whether <address>'s saved plan may be applied, nothing changed: its plan there, its blueprint
# and its references' outputs as they were planned, its target found (PIM_T_*). 1: PIM_RESULT
# refused or failed, PIM_DETAIL why. pim deployment apply's plan, and pim_apply_one's first part
pim_apply_ready() {
  local addr="$1" st status rec fp now key from ofp
  PIM_RESULT="" PIM_DETAIL=""
  pim_deployment "$addr" || _pim_fail "$PIM_ERR" || return 1
  st="$PIM_D_STATE" rec="$st/record.yml"
  pim_status "$st"; status="$REPLY"
  if [[ "$status" != planned || ! -f "$st/plan.tfplan" ]]; then
    PIM_RESULT=refused PIM_DETAIL="no saved plan (${status:-never planned}): pim deployment apply -n $addr"
    return 1
  fi
  # the blueprint as it was planned
  pim_find blueprints "$(yq -r '.blueprint' "$rec")" || _pim_fail "$PIM_ERR" || return 1
  _pim_fingerprint "$PIM_DIR" "$(yq -r '.implementation' "$rec")"
  fp=$(yq -r '.fingerprint' "$rec")
  if [[ "$REPLY" != "$fp" ]]; then
    now=$(anfs_res_ref "$PIM_DIR")
    PIM_RESULT=refused PIM_DETAIL="$PIM_ID moved since the plan (commit $(yq -r '.commit' "$rec") then, ${now:-none} now, or its files changed): pim deployment apply -n $addr"
    return 1
  fi
  # the references' outputs as they were planned
  while IFS=$'\t' read -r key from ofp; do
    [[ -n "$key" ]] || continue
    anfs_sha256 "$ANFS_PIM_STATE_HOME/${from%.*}/outputs.json" 2>/dev/null || REPLY=""
    [[ "$REPLY" == "$ofp" ]] || { PIM_RESULT=refused PIM_DETAIL="${from%.*} was applied again since the plan: pim deployment apply -n $addr"; return 1; }
  done < <(yq -r '.references // [] | .[] | .input + "	" + .from + "	" + (.outputs // "" | tostring)' "$rec")
  pim_target "$(yq -r '.target' "$rec")" || _pim_fail "$PIM_ERR" || return 1
}

pim_apply_one() {
  local addr="$1" st key log rec
  pim_apply_ready "$addr" || return 1
  st="$PIM_D_STATE" rec="$PIM_D_STATE/record.yml"
  local -a pairs=()
  _pim_cred_pairs pairs
  if ! pim_resolve "${pairs[@]}"; then
    PIM_RESULT=refused PIM_DETAIL="${PIM_UNRESOLVED[*]} did not resolve ($PIM_WHY)"
    PIM_ENV=()
    return 1
  fi
  _pim_log "$st" apply; log="$REPLY"
  if ! pim_tofu "$st" "$log" apply -input=false plan.tfplan; then
    PIM_ENV=()
    _pim_status "$st" failed; _pim_fail "tofu apply failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}"; return 1
  fi
  rm -f "$st/plan.tfplan"
  pim_tofu_words
  # the outputs: a remote state is read with its credentials (PIM_ENV, still resolved)
  if ! ( umask 077; for key in "${PIM_ENV[@]}"; do export "${key%%=*}=${key#*=}"; done
         TF_IN_AUTOMATION=1 "${TOFU[@]}" -chdir="$st" output -json > "$st/outputs.json.new" 2>> "$log" ); then
    PIM_ENV=()
    _pim_status "$st" failed; _pim_fail "applied, but tofu output failed (log: $(anfs_display "$log"))"; return 1
  fi
  PIM_ENV=()
  mv "$st/outputs.json.new" "$st/outputs.json"
  _pim_status "$st" applied
  local imported
  imported=$(yq -r '.changes.import // 0' "$rec")
  PIM_RESULT=applied
  PIM_DETAIL="$(yq -r '.implementation' "$rec")"
  [[ "$imported" == 0 ]] || PIM_DETAIL+="; imported $imported"
  PIM_DETAIL+="; outputs: $(yq -p json -oy -r 'keys | join(", ")' "$st/outputs.json")"
}
