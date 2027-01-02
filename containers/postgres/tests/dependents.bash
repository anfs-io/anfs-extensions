# Shared by postgres's and valkey's dependents.bats: a dependency's bind output, as every container
# in this repository that depends on it sees it. pcm exports each KEY=VALUE a bind hook prints as
# ANFS_PCM_<DEP>_<KEY> (kernel, pcm's deps.sh; anfs-xgpo4), so a compose file reading another name
# gets an empty value: GlitchTip's DATABASE_URL and Authentik's AUTHENTIK_POSTGRESQL__* did (cnfs's
# report b178c230). The hook runs with podman stubbed (the test's own); the compose file is rendered
# as compose config renders it, with the bind's values and nothing of the machine's.

CONTAINERS="$BATS_TEST_DIRNAME/../.."

# The containers here whose container.yml's depends_on names $1 (the map form or the list form)
dependents_of() {
  local f
  for f in "$CONTAINERS"/*/container.yml; do
    yq -e '.depends_on // {} | ((select(tag == "!!map") | keys) // .) | .[] | select(. == "'"$1"'")' \
      "$f" >/dev/null 2>&1 && basename "$(dirname "$f")"
  done
  return 0
}

# Compose's interpolation, enough for these files: $$, ${VAR}, ${VAR:-default}, ${VAR-default};
# an unset variable is empty, as compose makes it (with a warning)
render() {
  perl -pe 's/\$\$/\x00/g;
    s/\$\{([A-Za-z_][A-Za-z0-9_]*)(?:(:?)-([^}]*))?\}/
      defined $ENV{$1} && ($2 eq "" || $ENV{$1} ne "") ? $ENV{$1} : (defined $3 ? $3 : "")/ge;
    s/\x00/\$/g' "$1"
}

# Bind dependency $1 for each of its dependents with the hook's settings from their depends_on, and
# check each one's compose: no other name of the family, every ANFS_PCM_<DEP>_<KEY> it reads is a
# key the hook printed, and each line reading one renders with the value.
check_dependents() {
  local dep="$1" prefix name settings out
  prefix="ANFS_PCM_$(tr '[:lower:]-' '[:upper:]_' <<< "$dep")_"
  local -a names=()
  mapfile -t names < <(dependents_of "$dep")
  [ "${#names[@]}" -gt 0 ] || { echo "nothing depends on $dep"; return 1; }
  for name in "${names[@]}"; do
    local compose="$CONTAINERS/$name/compose.yml"
    if grep -nE "(^|[^A-Z0-9_])_?PCM_${prefix#ANFS_PCM_}" "$compose"; then
      echo "$name: reads a $dep value under a name pcm does not export (it exports $prefix<KEY>)"
      return 1
    fi
    settings=$(yq -r '.depends_on.'"$dep"' // {} | select(tag == "!!map") | to_entries | .[] | .key + "=" + .value' "$CONTAINERS/$name/container.yml")
    # shellcheck disable=SC2086 # the settings are key=value words
    out=$(ANFS_PCM_DEPENDENT="$name" "$CONTAINERS/$dep/bind" $settings 2>/dev/null) || { echo "$name: $dep's bind failed"; return 1; }
    (
      while IFS= read -r line; do
        [[ "$line" =~ ^[A-Z][A-Z0-9_]*= ]] && export "$prefix$line"
      done <<< "$out"
      src=() dst=()
      mapfile -t src < "$compose"
      mapfile -t dst < <(render "$compose")
      [ "${#src[@]}" -eq "${#dst[@]}" ] || { echo "$name: rendering changed the line count"; exit 1; }
      seen=0
      for i in "${!src[@]}"; do
        while [[ "${src[$i]}" =~ \$\{(${prefix}[A-Z0-9_]+)\} ]]; do
          key="${BASH_REMATCH[1]}"
          src[i]="${src[$i]//"\${$key}"/}"
          val="${!key-}"
          [ -n "$val" ] || { echo "$name: line $((i + 1)) reads $key, which $dep's bind does not print"; exit 1; }
          [[ "${dst[$i]}" == *"$val"* ]] || { echo "$name: line $((i + 1)) does not render $key"; exit 1; }
          seen=$((seen + 1))
        done
      done
      [ "$seen" -gt 0 ] || { echo "$name: depends on $dep and reads none of its values"; exit 1; }
    ) || return 1
  done
}
