#!/usr/bin/env bash
# pim deployment destroy (anfs-3eotf): take down what apply made; the deployment's file stays (the
# verbs' destroy, apply's inverse). Each deployment's destroy is a saved plan of its own, `tofu plan
# -destroy -out=destroy.tfplan` in its run folder, shown (each resource that goes, each kept), then
# applied as it is once confirmed. pim's state is cleaned only after tofu's destroy succeeds; a
# failure leaves it as it was.
#
# Three switches, each the person's answer to one question of anfs-3eotf (2026-12-30: Q1 a, Q2 b,
# Q3 b); the other value of each is built and tested too:
#
#   PIM_DESTROY_DEPENDENTS  cascade: a dependent that stands (a deployment whose input refers to
#                           this one's output, with state) is destroyed first, the last first (the
#                           reverse of apply's order), each planned, shown and named in the
#                           question; refuse: refused while one stands, each named (Q1)
#   PIM_DESTROY_CONFIRM     name: at a terminal the person types the address; without one, -y only
#                           with --confirm <its exact address> (an agent after the person's go);
#                           terminal: a person at a terminal only, -y refused (Q2)
#   PIM_DESTROY_DATA        keep: the resources its blueprint says hold data (blueprint.yml's
#                           data:, for the implementation), but those marked disposable, are left
#                           (tofu plan -destroy -exclude) and with them its state (status kept),
#                           listed by the plan and after the run, until --include-data; destroy:
#                           like the rest (Q3)
#
#   pim_destroy_order <address>   the deployments a destroy takes, in order, into PIM_DESTROY_ORDER
#                                 (dependents first, <address> last; refuse: <address> alone) and the
#                                 dependents that stand into PIM_DESTROY_BLOCKS ("<dependent>\t<input>
#                                 \t<what it refers to>" lines); 1 with PIM_ERR
#   pim_destroy_has_state <address>   whether it has made anything
#   pim_destroy_plan_one <address>    its destroy planned: PIM_RESULT (planned; none: nothing to
#                                 destroy; refused: credentials; failed), PIM_DETAIL, PIM_GOES and
#                                 PIM_KEPT (resource addresses in the implementation, arrays), and
#                                 PIM_KEPT_DATA (assoc: those of PIM_KEPT that hold data; the others
#                                 are kept with them, what they depend on: tofu keeps it)
#   pim_destroy_one <address>     its saved destroy plan applied, then its state cleaned (or kept,
#                                 with the data it keeps); PIM_RESULT (destroyed, kept, refused,
#                                 failed), PIM_DETAIL, PIM_KEPT, PIM_KEPT_DATA; deployment.destroyed
#                                 logged

PIM_DESTROY_DEPENDENTS=cascade
PIM_DESTROY_CONFIRM=name
PIM_DESTROY_DATA=keep

# Every deployment that refers to <address>'s outputs: "<dependent>\t<input>" lines
_pim_dependents_of() {
  local want="$1" addr space f key dep out
  pim_deployments_load
  while IFS=$'\t' read -r addr space f; do
    [[ -n "$addr" && "$addr" != "$want" ]] || continue
    pim_deployment "$addr" 2>/dev/null || continue
    while IFS=$'\t' read -r key dep out; do
      [[ -z "$key" || "$dep" != "$want" ]] || printf '%s\t%s\n' "$addr" "$key"
    done < <(_pim_refs)
  done <<< "$_PIM_DEPLOYMENTS"
}

pim_destroy_has_state() {
  local st="$ANFS_PIM_STATE_HOME/$1" status
  [[ -f "$st/record.yml" && -f "$st/main.tf" ]] || return 1
  pim_status "$st"; status="$REPLY"
  [[ "$status" != applied && "$status" != kept && ! -f "$st/outputs.json" ]] || return 0
  # a local state with a resource in it (a failed apply leaves what it made)
  [[ -s "$st/terraform.tfstate" ]] &&
    [[ "$(yq -p json -r '.resources // [] | length' "$st/terraform.tfstate" 2>/dev/null)" != 0 ]]
}

pim_destroy_order() {
  local addr="$1" a d key
  PIM_DESTROY_ORDER=() PIM_DESTROY_BLOCKS="" PIM_ERR=""
  # the dependents, every one down the chain, that stand
  local -A seen=([$addr]=1)
  local -a queue=("$addr") standing=()
  while [[ ${#queue[@]} -gt 0 ]]; do
    a="${queue[0]}" queue=("${queue[@]:1}")
    while IFS=$'\t' read -r d key; do
      [[ -n "$d" && -z "${seen[$d]:-}" ]] || continue
      seen[$d]=1
      queue+=("$d")
      pim_destroy_has_state "$d" || continue
      standing+=("$d")
      PIM_DESTROY_BLOCKS+="$d"$'\t'"$key"$'\t'"$a"$'\n'
    done < <(_pim_dependents_of "$a")
  done
  if [[ "$PIM_DESTROY_DEPENDENTS" != cascade || ${#standing[@]} -eq 0 ]]; then
    PIM_DESTROY_ORDER=("$addr")
    return 0
  fi
  # apply's order over them (a dependency before what refers to it), reversed
  pim_order "${standing[@]}" "$addr" || return 1
  local -A want=([$addr]=1)
  for a in "${standing[@]}"; do want[$a]=1; done
  local i
  for (( i = ${#PIM_ORDER[@]} - 1; i >= 0; i-- )); do
    [[ -z "${want[${PIM_ORDER[$i]}]:-}" ]] || PIM_DESTROY_ORDER+=("${PIM_ORDER[$i]}")
  done
}

# Resource addresses on stdin, one a line, into the array named $1: data sources left out, and
# module.<blueprint>. (the root module's) taken off
_pim_strip() {
  local -n _into="$1"
  local line
  _into=()
  while IFS= read -r line; do
    line="${line#module."$_PIM_B_NAME".}"
    [[ -n "$line" && "$line" != data.* && "$line" != *.data.* ]] || continue
    _into+=("$line")
  done
}

# Which of PIM_KEPT hold data (the addresses after the first, its blueprint's data: for the
# implementation; an address names each instance of it) into PIM_KEPT_DATA; the words for them into
# REPLY ("2 kept: 1 holds data, 1 it depends on")
_pim_kept_data() {
  local r d
  declare -gA PIM_KEPT_DATA=()
  for r in "${PIM_KEPT[@]}"; do
    for d in "$@"; do [[ "$r" != "$d" && "$r" != "${d}["* ]] || { PIM_KEPT_DATA[$r]=1; break; }; done
  done
  REPLY=""
  [[ ${#PIM_KEPT[@]} -gt 0 ]] || return 0
  local n=${#PIM_KEPT_DATA[@]} m=$(( ${#PIM_KEPT[@]} - ${#PIM_KEPT_DATA[@]} ))
  REPLY="${#PIM_KEPT[@]} kept: $n $( (( n == 1 )) && echo holds || echo hold) data"
  (( m == 0 )) || REPLY+=", $m $( (( n == 1 )) && echo it || echo they) $( (( n == 1 )) && echo depends || echo depend) on"
}

# tofu <args>... in <dir>, PIM_ENV exported to it alone, its stderr to <log>; its stdout
_pim_tofu_read() {
  local dir="$1" log="$2"
  shift 2
  pim_tofu_words
  ( for e in "${PIM_ENV[@]}"; do export "${e%%=*}=${e#*=}"; done
    TF_IN_AUTOMATION=1 "${TOFU[@]}" -chdir="$dir" "$@" ) 2>> "$log"
}

# The target's credentials and the record's sensitive inputs (what apply -n resolved), into
# PIM_ENV; 1: PIM_UNRESOLVED, PIM_WHY. A dependency's sensitive output is read from its outputs.json
_pim_destroy_env() {
  local rec="$1" key from
  local -a pairs=() deps=()
  _pim_cred_pairs pairs
  while IFS=$'\t' read -r key from; do
    [[ -n "$key" ]] || continue
    if [[ "$from" =~ $PIM_REF_RE && -f "$ANFS_PIM_STATE_HOME/${from%.*}/outputs.json" ]]; then
      deps+=("$key" "$from")
    else
      pairs+=("TF_VAR_$key" "$from")
    fi
  done < <(yq -r '.secrets // [] | .[] | .input + "	" + .from' "$rec")
  pim_resolve "${pairs[@]}" || return 1
  _pim_dep_secrets "${deps[@]}"
}

pim_destroy_plan_one() {
  local addr="$1" st rec log impl bp out all r
  PIM_RESULT="" PIM_DETAIL="" PIM_GOES=() PIM_KEPT=()
  pim_deployment "$addr" || _pim_fail "$PIM_ERR" || return 1
  st="$PIM_D_STATE" rec="$PIM_D_STATE/record.yml"
  if ! pim_destroy_has_state "$addr"; then
    PIM_RESULT=none PIM_DETAIL="nothing to destroy: it was never applied"
    return 0
  fi
  impl=$(yq -r '.implementation' "$rec") bp=$(yq -r '.blueprint' "$rec")
  _PIM_B_NAME="${bp##*/}"
  pim_target "$(yq -r '.target' "$rec")" || _pim_fail "$PIM_ERR" || return 1
  # what holds data and is not disposable: its blueprint's data: for the implementation, kept
  local -a excl=() data=()
  if [[ "$PIM_DESTROY_DATA" == keep ]] && ! ${CLI_OPT[include-data]:-false}; then
    pim_find blueprints "$bp" || _pim_fail "$PIM_ERR" || return 1
    pim_contract "$PIM_DIR" || _pim_fail "$bp: $PIM_ERR" || return 1
    read -r -a data <<< "${PIM_C_DATA[$impl]:-}"
    for r in "${data[@]}"; do excl+=("-exclude=module.$_PIM_B_NAME.$r"); done
  fi
  _PIM_KEEP_DATA[$addr]="${data[*]}"
  if ! _pim_destroy_env "$rec"; then
    PIM_ENV=()
    PIM_RESULT=refused PIM_DETAIL="stopped before planning: ${PIM_UNRESOLVED[*]} did not resolve ($PIM_WHY)"
    return 1
  fi
  _pim_log "$st" destroy; log="$REPLY"
  rm -f "$st/destroy.tfplan"
  if ! pim_tofu "$st" "$log" init -input=false; then
    PIM_ENV=(); _pim_fail "tofu init failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}"; return 1
  fi
  if ! pim_tofu "$st" "$log" plan -destroy -input=false -out=destroy.tfplan "${excl[@]}"; then
    PIM_ENV=(); rm -f "$st/destroy.tfplan"
    _pim_fail "tofu plan -destroy failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}"; return 1
  fi
  # what goes (the saved plan's deletes) and what stays (the state's others)
  printf '\n$ tofu show -json destroy.tfplan; tofu state list  # %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$log"
  if ! out=$(_pim_tofu_read "$st" "$log" show -json -no-color destroy.tfplan |
      yq -p json -oy -r '.resource_changes // [] | .[] | select(.mode == "managed" and (.change.actions | any_c(. == "delete"))) | .address') ||
    ! all=$(_pim_tofu_read "$st" "$log" state list); then
    PIM_ENV=(); rm -f "$st/destroy.tfplan"
    _pim_fail "tofu could not read the destroy plan or the state (log: $(anfs_display "$log"))"; return 1
  fi
  PIM_ENV=()
  _pim_strip PIM_GOES <<< "$out"
  local -a every=()
  _pim_strip every <<< "$all"
  local -A going=()
  for r in "${PIM_GOES[@]}"; do going[$r]=1; done
  for r in "${every[@]}"; do [[ -n "${going[$r]:-}" ]] || PIM_KEPT+=("$r"); done
  _pim_kept_data "${data[@]}"
  PIM_RESULT=planned
  PIM_DETAIL="$impl on $PIM_T_ID: ${#PIM_GOES[@]} to destroy${REPLY:+, $REPLY} (tofu apply destroy.tfplan)"
}

# The data: addresses each deployment's destroy plan kept, space-separated (pim_destroy_one
# classifies what is left by them)
declare -gA _PIM_KEEP_DATA=()

pim_destroy_one() {
  local addr="$1" st rec log impl target bp
  PIM_RESULT="" PIM_DETAIL="" PIM_KEPT=()
  declare -gA PIM_KEPT_DATA=()
  pim_deployment "$addr" || _pim_fail "$PIM_ERR" || return 1
  st="$PIM_D_STATE" rec="$PIM_D_STATE/record.yml"
  [[ -f "$st/destroy.tfplan" ]] || _pim_fail "its destroy plan is gone: pim deployment destroy $addr" || return 1
  impl=$(yq -r '.implementation' "$rec") target=$(yq -r '.target' "$rec") bp=$(yq -r '.blueprint' "$rec")
  _PIM_B_NAME="${bp##*/}"
  pim_target "$target" || _pim_fail "$PIM_ERR" || return 1
  if ! _pim_destroy_env "$rec"; then
    PIM_ENV=(); rm -f "$st/destroy.tfplan"
    PIM_RESULT=refused PIM_DETAIL="${PIM_UNRESOLVED[*]} did not resolve ($PIM_WHY): nothing destroyed"
    return 1
  fi
  _pim_log "$st" destroy; log="$REPLY"
  if ! pim_tofu "$st" "$log" apply -input=false destroy.tfplan; then
    PIM_ENV=(); rm -f "$st/destroy.tfplan"
    _pim_fail "tofu destroy failed (log: $(anfs_display "$log")): ${PIM_TAIL##*$'\n'}; pim's record and outputs are as they were: pim deployment destroy $addr to retry"
    return 1
  fi
  # what is left in the state: the resources kept (they hold data)
  local left
  left=$(_pim_tofu_read "$st" "$log" state list) || left=""
  PIM_ENV=()
  _pim_strip PIM_KEPT <<< "$left"
  local -a data=()
  read -r -a data <<< "${_PIM_KEEP_DATA[$addr]:-}"
  _pim_kept_data "${data[@]}"
  rm -f "$st/destroy.tfplan" "$st/plan.tfplan" "$st/outputs.json"
  if [[ ${#PIM_KEPT[@]} -gt 0 ]]; then
    # its state stays, with the kept resources in it
    K="${PIM_KEPT[*]}" yq -i '.status = "kept" | .kept = (strenv(K) | split(" "))' "$rec"
    PIM_RESULT=kept
    PIM_DETAIL="$impl; $REPLY: ${PIM_KEPT[*]}"
  else
    # cleaned: the run folder, all but its logs
    find "$st" -mindepth 1 -maxdepth 1 ! -name logs -exec rm -rf {} +
    PIM_RESULT=destroyed
    PIM_DETAIL="$impl; its state cleaned (its logs kept)"
  fi
  # shellcheck source=/dev/null
  declare -F anfs_event_log >/dev/null || source "$_ANFS_LIB_DIR/events.sh"
  anfs_event_log --at "${PIM_D_FILE%/*}" deployment.destroyed "$addr" "blueprint=$bp" "target=$target" \
    "implementation=$impl" "kept=${#PIM_KEPT[@]}"
  return 0
}
