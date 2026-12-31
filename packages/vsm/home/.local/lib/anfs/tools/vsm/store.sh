#!/usr/bin/env bash
# An organisation's secrets (sardine anfs-ftkl4 Q1-Q4 and Q10): age-in-git, read with this host's
# own age key, through anfs's secrets contract (`anfs secret`, core's lib/anfs/secrets.sh, whose
# adapter is vsm's ~/.local/lib/anfs.d/vsm/secret).
#
# THE KEY: one age identity per host, for every organisation: $ANFS_VSM_STATE_HOME/age.key (0600,
# its directory 0700), made once by `vsm key create` with age-keygen (anfs/age); its public half
# is the line age-keygen writes in it (`# public key: age1...`), else `age-keygen -y`. Never
# printed, never copied, never in argv: fnox gets its path (FNOX_AGE_KEY_FILE).
#
# THE STORE: secrets/secrets.toml in the organisation's default source (<org>/anfs, its .anfs
# repository: `anfs source path <org>/anfs`), a fnox config of its own:
#
#   [providers.readers]
#   type = "age"
#   recipients = [
#     "age1...", # roberts-macbook-pro
#   ]
#
#   [secrets]
#   GITHUB_APP_CLIENT_ID = { provider = "readers", value = "<age ciphertext>" }
#
# One provider, `readers`: each value is encrypted to every recipient, so every reader decrypts it
# with its own key alone; the names are readable, the values not. A reader's name is the comment
# after its key (fnox refuses keys of its own in a provider). A secret's name is fnox's (an
# environment variable's): <org>/<name>'s <name> upper-cased, - as _.
#
# fnox runs isolated: every FNOX_* of the caller unset, FNOX_CONFIG_DIR an empty directory of
# vsm's (so no global config, no person's provider and no project's fnox.toml mixes in), the file
# named by --config, no daemon, --non-interactive, stdin closed or the value's pipe.

VSM_STORE_PROVIDER=readers
VSM_STORE_SUFFIX="secrets/secrets.toml"
# An age X25519 recipient (Bech32, lower case)
VSM_AGE_PUB_RE='^age1[02-9ac-hj-np-z]{58}$'
# A secret's name, and an organisation's
VSM_SNAME_RE='^[A-Za-z_][A-Za-z0-9_-]*$'
VSM_ORG_RE='^[a-z0-9][a-z0-9_-]*$'

# This host's key file, into REPLY
vsm_key_file() { REPLY="$ANFS_VSM_STATE_HOME/age.key"; }

# This host's name, for a reader's comment: hostname -s, lower case, [a-z0-9-] (_VSM_HOSTNAME: a
# test's), into REPLY
vsm_host_name() {
  local h="${_VSM_HOSTNAME:-}"
  [[ -n "$h" ]] || h=$(hostname -s 2>/dev/null) || h=""
  h=${h,,} h=${h//[^a-z0-9-]/-}
  REPLY=${h:-host}
}

# age-keygen's path into REPLY; 69 when anfs/age is not installed
vsm_age_keygen() {
  REPLY=$(command -v age-keygen 2>/dev/null) && return 0
  REPLY=""
  return 69
}

# This host's public key into REPLY: the key file's own line, else age-keygen -y. 77 when there is
# no key (or it cannot be read), 69 when only age-keygen could say and it is not here
vsm_key_pub() {
  local f line
  vsm_key_file; f=$REPLY
  REPLY=""
  [[ -f "$f" && -r "$f" ]] || return 77
  while IFS= read -r line; do
    if [[ "$line" == "# public key: "* ]]; then
      line=${line#"# public key: "}
      [[ "$line" =~ $VSM_AGE_PUB_RE ]] && { REPLY=$line; return 0; }
    fi
  done < "$f"
  vsm_age_keygen || return 69
  line=$("$REPLY" -y "$f" </dev/null 2>/dev/null) || { REPLY=""; return 77; }
  line=${line%%$'\n'*}
  [[ "$line" =~ $VSM_AGE_PUB_RE ]] || { REPLY=""; return 77; }
  REPLY=$line
}

# Make this host's key when it has none: 0 made, 1 there already; dies 69 without age-keygen
vsm_key_make() {
  local f dir
  vsm_key_file; f=$REPLY dir=${REPLY%/*}
  [[ ! -e "$f" ]] || return 1
  vsm_age_keygen || anfs_fail_next 69 "ppm install anfs/age" "no age-keygen to make this host's key with"
  mkdir -p -- "$dir" && chmod 700 "$dir" || anfs_die "could not make $(anfs_display "$dir")"
  ( umask 077; "$REPLY" -o "$f" </dev/null >/dev/null 2>&1 ) ||
    { rm -f -- "$f"; anfs_die "could not make this host's key ($REPLY -o $(anfs_display "$f"))"; }
  chmod 600 "$f"
  return 0
}

# A secret's name as fnox's (upper case, - as _), into REPLY
vsm_store_key() {
  REPLY=${1//-/_}
  REPLY=${REPLY^^}
}

# Split <org>/<name> into VSM_N_ORG and VSM_N_NAME (VSM_N_ORG empty for a bare name, the
# person's); 64 when it is no name
vsm_name_split() {
  local n="$1"
  VSM_N_ORG="" VSM_N_NAME=$n
  if [[ "$n" == */* ]]; then VSM_N_ORG=${n%%/*} VSM_N_NAME=${n#*/}; fi
  [[ -z "$VSM_N_ORG" || "$VSM_N_ORG" =~ $VSM_ORG_RE ]] || return 64
  [[ "$VSM_N_NAME" =~ $VSM_SNAME_RE ]] || return 64
}

# The organisation's store: its file into REPLY, its source's checkout into VSM_STORE_SRC. 69 (and
# VSM_WHY) when the organisation's source is not on this host
VSM_STORE_SRC="" VSM_WHY=""
vsm_store_file() {
  local org="$1" path
  VSM_STORE_SRC="" VSM_WHY="" REPLY=""
  path=$(anfs source path "$org/anfs" 2>/dev/null </dev/null) || path=""
  path=${path%%$'\n'*}
  if [[ -z "$path" || ! -d "$path" ]]; then
    VSM_WHY="$org's source ($org/anfs, its .anfs) is not on this host (anfs source pull $org/anfs)"
    return 69
  fi
  VSM_STORE_SRC=$(cd -P -- "$path" && pwd -P)
  REPLY="$VSM_STORE_SRC/$VSM_STORE_SUFFIX"
}

# The readers of a store file into VSM_RD_KEY and VSM_RD_NAME (the comment after each key; empty
# when none), in the file's order: the recipients of [providers.readers]
VSM_RD_KEY=() VSM_RD_NAME=()
vsm_store_readers() {
  local f="$1" key name
  VSM_RD_KEY=() VSM_RD_NAME=()
  [[ -f "$f" ]] || return 0
  while IFS=$'\t' read -r key name; do
    [[ -n "$key" ]] || continue
    VSM_RD_KEY+=("$key") VSM_RD_NAME+=("$name")
  done < <(awk -v sect="[providers.$VSM_STORE_PROVIDER]" '
    /^[[:space:]]*\[/ { s = $0; sub(/[[:space:]]*(#.*)?$/, "", s); sub(/^[[:space:]]*/, "", s); insec = (s == sect); inrec = 0 }
    insec && /^[[:space:]]*recipients[[:space:]]*=/ { inrec = 1 }
    inrec {
      line = $0; name = ""
      if (match(line, /#.*/)) { name = substr(line, RSTART + 1); line = substr(line, 1, RSTART - 1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", name) }
      while (match(line, /"[^"]*"/)) { k = substr(line, RSTART + 1, RLENGTH - 2); line = substr(line, RSTART + RLENGTH); n++; keys[n] = k; names[n] = name }
      # a comment names the one key on its line; several on one line: none named
      if (name != "" && n > 0) { c = 0; for (i = n; i > 0 && names[i] == name; i--) c++; if (c > 1) for (i = n; i > n - c; i--) names[i] = "" }
      if ($0 ~ /\]/) inrec = 0
    }
    END { for (i = 1; i <= n; i++) printf "%s\t%s\n", keys[i], names[i] }' "$f")
}

# The secret names a store holds (fnox's), one per line
vsm_store_names() {
  [[ -f "$1" ]] || return 0
  yq -p toml -o yaml -r '(.secrets // {}) | keys | .[]' "$1" 2>/dev/null || true
}

# The index of this host's key among the readers into REPLY; 1 when it is not one
vsm_store_this() {
  local i pub="$1"
  for (( i = 0; i < ${#VSM_RD_KEY[@]}; i++ )); do
    [[ "${VSM_RD_KEY[i]}" != "$pub" ]] || { REPLY=$i; return 0; }
  done
  return 1
}

# The store's header and provider, for a new file, with VSM_RD_* as its readers, on stdout
_vsm_store_new() {
  local org="$1"
  cat <<EOF
# $org's secrets: each value is age ciphertext, encrypted to every reader below, so each reader
# (a host) decrypts it with its own key alone; the names are readable, the values not.
# Read: anfs secret get $org/<name>. Changed only by anfs secret set and anfs secret reader
# add|remove (anfs/vsm), never by hand: a value edited here is no longer decryptable.

EOF
  _vsm_store_provider
}

_vsm_store_provider() {
  local i
  printf '[providers.%s]\ntype = "age"\n' "$VSM_STORE_PROVIDER"
  _vsm_store_recipients
}

_vsm_store_recipients() {
  local i
  printf 'recipients = [\n'
  for (( i = 0; i < ${#VSM_RD_KEY[@]}; i++ )); do
    printf '  "%s",%s\n' "${VSM_RD_KEY[i]}" "${VSM_RD_NAME[i]:+ # ${VSM_RD_NAME[i]}}"
  done
  printf ']\n'
}

# Write the store <file> with VSM_RD_* as its readers: a new file whole, else its recipients
# replaced and every other line kept. Through a temp file beside it, then mv. Usage:
# vsm_store_write <file> <org>
vsm_store_write() {
  local f="$1" org="$2" tmp recs
  mkdir -p -- "${f%/*}" || anfs_die "could not make $(anfs_display "${f%/*}")"
  tmp=$(mktemp "${f%/*}/.secrets.toml.XXXXXX") || anfs_die "could not write in $(anfs_display "${f%/*}")"
  if [[ ! -f "$f" ]]; then
    _vsm_store_new "$org" > "$tmp" || { rm -f -- "$tmp"; anfs_die "could not write $(anfs_display "$f")"; }
  elif ! grep -Eq "^[[:space:]]*\[providers\.$VSM_STORE_PROVIDER\]" "$f"; then
    { cat -- "$f"; printf '\n'; _vsm_store_provider; } > "$tmp" || { rm -f -- "$tmp"; anfs_die "could not write $(anfs_display "$f")"; }
  else
    recs=$(_vsm_store_recipients)
    R="$recs" awk -v sect="[providers.$VSM_STORE_PROVIDER]" '
      BEGIN { recs = ENVIRON["R"] }
      /^[[:space:]]*\[/ { s = $0; sub(/[[:space:]]*(#.*)?$/, "", s); sub(/^[[:space:]]*/, "", s); if (insec && !done) { print recs; done = 1 } insec = (s == sect) }
      insec && /^[[:space:]]*recipients[[:space:]]*=/ { skip = 1 }
      skip { if ($0 ~ /\]/) { skip = 0; if (!done) { print recs; done = 1 } } next }
      { print }
      END { if (insec && !done) print recs }' "$f" > "$tmp" || { rm -f -- "$tmp"; anfs_die "could not write $(anfs_display "$f")"; }
  fi
  chmod 644 "$tmp"
  mv -f -- "$tmp" "$f" || { rm -f -- "$tmp"; anfs_die "could not write $(anfs_display "$f")"; }
}

# fnox on a store, isolated (above), in the store's directory: <args...> after the global flags.
# Its stdin is this one's (the value's pipe, or /dev/null); its output is the caller's to keep or
# drop. Usage: vsm_store_fnox <file> <args...>
vsm_store_fnox() {
  local f="$1" key empty
  shift
  vsm_key_file; key=$REPLY
  empty="$ANFS_VSM_STATE_HOME/fnox-none"
  [[ -d "$empty" ]] || { mkdir -p -- "$empty" && chmod 700 "$empty"; } || return 69
  # empty, or it is no isolation: a config.toml there would be fnox's global config
  [[ -z "$(ls -A -- "$empty")" ]] || { echo "vsm: $(anfs_display "$empty") is not empty: fnox would read it as its global config (remove what is there)" >&2; return 69; }
  (
    unset "${!FNOX_@}"
    export FNOX_CONFIG_DIR="$empty" FNOX_AGE_KEY_FILE="$key" FNOX_NON_INTERACTIVE=1
    cd -- "${f%/*}" || exit 69
    exec fnox --no-daemon --non-interactive --no-color -c "$f" "$@"
  )
}

# fnox, or 69 naming its package
vsm_fnox_ok() {
  local empty="$ANFS_VSM_STATE_HOME/fnox-none"
  command -v fnox >/dev/null 2>&1 || { VSM_WHY="no fnox on this host (ppm install anfs/fnox)"; return 69; }
  # vsm_store_fnox's empty global config: anything in it would be fnox's global config
  [[ ! -d "$empty" || -z "$(ls -A -- "$empty")" ]] ||
    { VSM_WHY="$(anfs_display "$empty") is not empty: fnox would read it as its global config (remove what is there)"; return 69; }
}

# The value of <org>/<name> into _VSM_VALUE (--trace off while it is held: the caller's); the
# contract's exit and VSM_WHY when it cannot. Usage: vsm_store_get <org> <name>
vsm_store_get() {
  local org="$1" name="$2" f k pub out rc=0
  _VSM_VALUE="" VSM_WHY=""
  vsm_fnox_ok || return
  vsm_store_file "$org" || return
  f=$REPLY
  [[ -f "$f" ]] || { VSM_WHY="$org has no secrets here: $(anfs_display "$f") is not there (anfs secret reader add $org makes it)"; return 69; }
  vsm_store_key "$name"; k=$REPLY
  vsm_store_names "$f" | grep -qxF -- "$k" || { VSM_WHY="no secret $org/$name in $org's store"; return 1; }
  vsm_key_pub || { rc=$?; (( rc == 77 )) && VSM_WHY="this host has no key to read $org's secrets with (vsm key create)" || VSM_WHY="no age-keygen to read this host's key with (ppm install anfs/age)"; return "$rc"; }
  pub=$REPLY
  vsm_store_readers "$f"
  vsm_store_this "$pub" || { VSM_WHY="this host is not one of $org's readers (on a reader: anfs secret reader add $org $pub --name $(vsm_host_name; printf %s "$REPLY"))"; return 1; }
  out=$(vsm_store_fnox "$f" --if-missing error get "$k" </dev/null 2>/dev/null) || rc=$?
  if (( rc != 0 )); then
    out=""
    VSM_WHY="$org/$name could not be decrypted with this host's key: encrypted before this host was a reader? (a reader runs anfs secret reader add $org again)"
    return 1
  fi
  _VSM_VALUE=${out%$'\n'}
  out=""
}

# The values of <name>... that <org>'s store holds, for a command's wrapper (anfs secret export):
# `NAME=value` and a NUL each on stdout, in the order asked, a name it does not hold left out. 0 when
# one was printed; 1 (VSM_WHY) when none is here: the organisation's source or store is not on this
# host, it holds none of them, this host is not one of its readers, or none decrypts; 69 or 77 (and
# VSM_WHY) as get's, only once it holds one of them, so an organisation with none stays quiet. The
# store is read once; one fnox per name it holds. --trace is the caller's to turn off. Usage:
# vsm_store_export <org> <name>...
vsm_store_export() {
  local org="$1" f k pub out name n=0 rc=0
  shift
  VSM_WHY=""
  vsm_store_file "$org" || { VSM_WHY="no secrets of $org here: $VSM_WHY"; return 1; }
  f=$REPLY
  [[ -f "$f" ]] || { VSM_WHY="$org has no secrets here ($(anfs_display "$f") is not there)"; return 1; }
  local -A held=()
  while IFS= read -r k; do [[ -z "$k" ]] || held[$k]=1; done < <(vsm_store_names "$f")
  local -a want=()
  for name in "$@"; do
    vsm_store_key "$name"
    [[ -z "${held[$REPLY]+x}" ]] || want+=("$name")
  done
  (( ${#want[@]} )) || { VSM_WHY="none of them in $org's store"; return 1; }
  vsm_fnox_ok || return
  vsm_key_pub || { rc=$?; (( rc == 77 )) && VSM_WHY="this host has no key to read $org's secrets with (vsm key create)" || VSM_WHY="no age-keygen to read this host's key with (ppm install anfs/age)"; return "$rc"; }
  pub=$REPLY
  vsm_store_readers "$f"
  vsm_store_this "$pub" || { VSM_WHY="this host is not one of $org's readers (on a reader: anfs secret reader add $org $pub --name $(vsm_host_name; printf %s "$REPLY"))"; return 1; }
  for name in "${want[@]}"; do
    vsm_store_key "$name"; k=$REPLY
    rc=0
    out=$(vsm_store_fnox "$f" --if-missing error get "$k" </dev/null 2>/dev/null) || rc=$?
    (( rc == 0 )) || continue
    printf '%s=%s\0' "$name" "${out%$'\n'}"
    n=$(( n + 1 ))
  done
  out=""
  (( n )) || { VSM_WHY="none of them could be decrypted with this host's key: encrypted before this host was a reader? (a reader runs anfs secret reader add $org again)"; return 1; }
}

# The person's own secret <name> (their fnox values file, through fnox's generated config) into
# _VSM_VALUE; the contract's exit and VSM_WHY when it cannot. Usage: vsm_own_get <name>
vsm_own_get() {
  local name="$1" k dir out rc=0
  _VSM_VALUE="" VSM_WHY=""
  vsm_fnox_ok || return
  vsm_store_key "$name"; k=$REPLY
  dir="$XDG_STATE_HOME/fnox"
  [[ -f "$dir/config.toml" ]] || { VSM_WHY="your fnox config is not made yet (a new shell makes it: anfs/fnox's fnox.sh)"; return 69; }
  out=$(
    unset "${!FNOX_@}"
    export FNOX_CONFIG_DIR="$dir" FNOX_DAEMON_SOCKET_DIR="$dir/daemon" FNOX_NON_INTERACTIVE=1
    cd / && exec fnox --non-interactive --no-color --if-missing error get "$k" --timeout "${ANFS_VSM_TIMEOUT}s" </dev/null 2>/dev/null
  ) || rc=$?
  if (( rc == 0 )); then
    _VSM_VALUE=${out%$'\n'}
    out=""
    return 0
  fi
  out=""
  # declared? (fnox list calls no provider)
  if (
    unset "${!FNOX_@}"
    export FNOX_CONFIG_DIR="$dir" FNOX_NON_INTERACTIVE=1
    cd / && exec fnox --no-daemon --no-color list </dev/null 2>/dev/null
  ) | awk -v k="$k" '$1 == k { f = 1 } END { exit !f }'; then
    VSM_WHY="$name is in your values file but could not be read: your password manager is locked or signed out, or it waited on you (fnox check)"
    return 77
  fi
  VSM_WHY="no secret $name in your fnox files (vsm secret list)"
  return 1
}
