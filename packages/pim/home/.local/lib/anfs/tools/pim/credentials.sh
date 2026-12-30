#!/usr/bin/env bash
# pim: a target's credentials, and a deployment's sensitive inputs, resolved for the one tofu
# process (anfs-mnbg: credentials are the target's; nothing machine-wide, never another
# organisation's run). This is the seam: a reference (op://..., a vault path) goes to the resolver
# and its value comes back into this process, kept in an array, exported only inside the subshell
# that runs tofu (tofu.sh), masked in everything it prints, never written to a file.
#
# The resolver is ANFS_PIM_RESOLVER: a command given one reference as its argument, printing the value
# on stdout, exit 0; anything else is "did not resolve". Empty (the default): fnox (anfs-w1k16), the
# references of one run in one call (`fnox -c <config> export -f json <keys>`, one Touch ID): a
# private config of references only, each its secrets manager by its scheme (PIM_FNOX_MANAGERS:
# op:// is fnox's 1password provider), removed after; a reference no manager takes, or no fnox, is
# "did not resolve", said why. The tests' resolver and fnox are fakes.
#
#   pim_resolve <NAME> <ref>...   each pair resolved into PIM_ENV (NAME=value entries, an array);
#                                 1 when any did not, with PIM_UNRESOLVED (the names) and PIM_WHY
#   pim_env_names                 the names in PIM_ENV, one per line (for masking)

PIM_ENV=() PIM_UNRESOLVED=() PIM_WHY=""

# The secrets managers fnox resolves a reference for, by the reference's scheme: one
# <scheme>=<fnox provider type> word each
PIM_FNOX_MANAGERS="op=1password"

pim_resolve() {
  local name ref value rc=0
  local -a cmd=()
  PIM_ENV=() PIM_UNRESOLVED=() PIM_WHY=""
  [[ $# -gt 0 ]] || return 0
  [[ -n "${ANFS_PIM_RESOLVER:-}" ]] || { _pim_resolve_fnox "$@"; return; }
  read -r -a cmd <<< "$ANFS_PIM_RESOLVER"
  while [[ $# -ge 2 ]]; do
    name="$1" ref="$2"
    shift 2
    if [[ ${#cmd[@]} -eq 0 ]]; then PIM_UNRESOLVED+=("$name"); rc=1; continue; fi
    if value=$("${cmd[@]}" "$ref" </dev/null 2>/dev/null) && [[ -n "$value" ]]; then
      PIM_ENV+=("$name=$value")
    else
      PIM_UNRESOLVED+=("$name") rc=1
      PIM_WHY="the resolver ($(anfs_display "${cmd[0]}")) did not resolve $(_pim_join ", " "${PIM_UNRESOLVED[@]}")"
    fi
  done
  value=""
  return "$rc"
}

# pim_resolve's default: every pair through one fnox call (above)
_pim_resolve_fnox() {
  local name ref scheme type m i dir cfg out value rc=0 body="" err
  local -a names=() keys=() bad=()
  local -A types=()
  while [[ $# -ge 2 ]]; do
    name="$1" ref="$2"
    shift 2
    type="" scheme="${ref%%://*}"
    if [[ "$ref" == *://* ]]; then
      for m in $PIM_FNOX_MANAGERS; do [[ "${m%%=*}" != "$scheme" ]] || type="${m#*=}"; done
    fi
    # a reference is one line of plain text: written into the config as a TOML string
    if [[ -z "$type" || "$ref" == *[$'\n\r\t"\\']* ]]; then
      PIM_UNRESOLVED+=("$name") bad+=("$name")
      continue
    fi
    types[$type]=1
    names+=("$name") keys+=("PIM_${#keys[@]}")
    body+="${keys[-1]} = { provider = \"pim_$type\", value = \"$ref\", if_missing = \"error\" }"$'\n'
  done
  if [[ ${#bad[@]} -gt 0 ]]; then
    PIM_UNRESOLVED+=("${names[@]}")
    PIM_WHY="no secrets manager takes the reference of $(_pim_join ", " "${bad[@]}") (fnox: $PIM_FNOX_MANAGERS; or ANFS_PIM_RESOLVER)"
    return 1
  fi
  if ! command -v fnox >/dev/null 2>&1; then
    PIM_UNRESOLVED+=("${names[@]}")
    PIM_WHY="fnox is not installed (ppm install stack/op; or ANFS_PIM_RESOLVER)"
    return 1
  fi
  dir=$(mktemp -d "${TMPDIR:-/tmp}/pim-fnox.XXXXXX") && chmod 700 "$dir" ||
    { PIM_UNRESOLVED+=("${names[@]}"); PIM_WHY="no private folder for fnox's config"; return 1; }
  cfg="$dir/fnox.toml"
  {
    printf '# pim'"'"'s references for one run (anfs-w1k16): references only, never a value; removed after\n'
    for type in "${!types[@]}"; do printf '[providers.pim_%s]\ntype = "%s"\n\n' "$type" "$type"; done
    printf '[secrets]\n%s' "$body"
  } > "$cfg"
  if out=$(cd -- "$dir" && fnox -c "$cfg" export -f json "${keys[@]}" </dev/null 2>"$dir/err"); then
    for i in "${!keys[@]}"; do
      value=$(printf '%s' "$out" | K="${keys[$i]}" yq -p json -r '.secrets[strenv(K)] // ""' 2>/dev/null) || value=""
      if [[ -n "$value" ]]; then PIM_ENV+=("${names[$i]}=$value"); else PIM_UNRESOLVED+=("${names[$i]}") rc=1; fi
    done
    [[ $rc -eq 0 ]] || PIM_WHY="fnox gave no value for $(_pim_join ", " "${PIM_UNRESOLVED[@]}")"
  else
    PIM_UNRESOLVED+=("${names[@]}") rc=1
    err=$(grep -v '^[[:space:]]*$' "$dir/err" 2>/dev/null | tail -n 1 | cut -c1-200) || err=""
    PIM_WHY="fnox did not resolve them${err:+: $err}"
  fi
  rm -rf -- "$dir"
  out="" value=""
  return "$rc"
}

pim_env_names() {
  local e
  for e in "${PIM_ENV[@]}"; do printf '%s\n' "${e%%=*}"; done
}
