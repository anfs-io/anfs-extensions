#!/usr/bin/env bats
# mx: choosing spaces, the windows create makes (idempotent, a live coordinator skipped), the
# harness's command line (its declaration, --continue, ANFS_MX_HARNESS_ARGS, --), list's merge, show,
# remove's confirm and attach. In a temp HOME with every XDG directory inside it; wsm, agm, ppm,
# ps and tmux are fakes first on PATH: wsm, agm and ppm answer fixed JSON, tmux keeps its windows
# in a file and records its argv (one call a line, the words joined by |). No tmux server is
# reached and no harness runs. The harness is a made-up one (acme), so mx names none.
#   bats packages/mx/tests/mx.bats </dev/null

unset ANFS_JOB _ANFS_JOB_SAID  # a person's ANFS_JOB never reaches a test (lib/anfs/job.sh)

setup() {
  PKG="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  TOOL="$PKG/home/.local/bin/mx"
  local lib="${ANFS_TEST_LIB:-${ANFS_LIB:-}}" a
  if [[ -z "$lib" ]] && a=$(command -v anfs); then
    a=$(cd -P "${a%/*}" && pwd -P)/${a##*/}
    while [[ ! -d "${a%/*/*}/lib/anfs" && -L "$a" ]]; do
      a=$(cd -P "${a%/*}" && cd -P "$(dirname "$(readlink "$a")")" && pwd -P)/$(basename "$(readlink "$a")")
    done
    lib="${a%/*/*}/lib/anfs"
  fi
  [[ -f "$lib/bash.sh" && -f "$lib/table.sh" ]] || skip "anfs's libraries are not at ${lib:-(no anfs)}"
  lib=$(cd -P "$lib" && pwd -P)
  T=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  mkdir -p "$T/home/.config/anfs/tools/mx" "$T/bin" "$T/tmux"
  ln -s "$PKG/home/.config/anfs/tools/mx/mx.env" "$T/home/.config/anfs/tools/mx/mx.env"
  # nothing of the caller's: its settings, its directories, its colour, a harness's, its tmux
  unset $(for _p in ${_ANFS_TEST_UNSET:-}; do compgen -v "$_p"; done) "${!ANFS_MX_@}" "${!ANFS_@}" NO_COLOR CLICOLOR CLICOLOR_FORCE FORCE_COLOR TMUX TMUX_PANE
  export HOME="$T/home"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
  export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
  export XDG_RUNTIME_DIR="$T/run"
  export ANFS_LIB="$lib" ANFS_LOG=off ANFS_EVENT_LOG=off COLUMNS=80
  export FAKE="$T"
  S="$T/spaces"
  mkdir -p "$S/anfs" "$S/anfs/marketing" "$S/lgat/next" "$S/lgat/orig" "$S/cnfs/technical" "$S/rws/technical"
  fakes
  export PATH="$T/bin:$PATH"
  [ "$(command -v tmux)" = "$T/bin/tmux" ] && [ "$(command -v wsm)" = "$T/bin/wsm" ]
  [ "$(command -v agm)" = "$T/bin/agm" ] && [ "$(command -v ppm)" = "$T/bin/ppm" ] && [ "$(command -v ps)" = "$T/bin/ps" ]
}

# The fakes. wsm: eight spaces; anfs's coordinator live (pid 300, a child of pane 30) and
# rws/technical's (pid 500, in no pane); lgat/spikes and roteoh not installed. agm: every space's
# harness is acme, lgat/orig's none. ppm: another harness's declaration, then acme's. ps: 300's
# parent is 30.
fakes() {
  local sp
  sp() { # space state dir harness lease pid
    local holder=null
    [[ -z "${6:-}" ]] || holder="{\"kind\":\"acme\",\"pid\":$6}"
    printf '{"space":"%s","state":"%s","dir":%s,"harness":%s,"lease_summary":%s,"coordinator_holder":%s}' \
      "$1" "$2" "${3:+\"$S/$3\"}" "${4:+\"$4\"}" "${5:+\"$5\"}" "$holder" | sed 's/:,/:null,/g'
  }
  {
    printf '['
    sp anfs ok anfs acme "live, 3s ago" 300; printf ,
    sp anfs/marketing ok anfs/marketing; printf ,
    sp lgat/next ok lgat/next; printf ,
    sp lgat/orig ok lgat/orig; printf ,
    sp lgat/spikes "not installed"; printf ,
    sp cnfs/technical ok cnfs/technical "" "expired, 2h ago"; printf ,
    sp rws/technical ok rws/technical acme "live, 9s ago" 500; printf ,
    sp roteoh "not installed"
    printf ']\n'
  } > "$T/wsm.json"
  yq -p json -o json '.' "$T/wsm.json" >/dev/null
  cat > "$T/bin/wsm" <<'SH'
#!/usr/bin/env bash
echo "wsm $*" >> "$FAKE/calls"
[[ "$1 $2 $3 $4" == "ls --space all --json" ]] && { cat "$FAKE/wsm.json"; exit 0; }
echo "fake wsm: $*" >&2; exit 2
SH
  cat > "$T/bin/agm" <<'SH'
#!/usr/bin/env bash
echo "agm $* (in $PWD)" >> "$FAKE/calls"
[[ "$1 $2 $4" == "coordinator show --json" ]] || { echo "fake agm: $*" >&2; exit 2; }
h="\"${FAKE_HARNESS:-acme}\""; [[ "$3" != lgat/orig ]] || h=null
# the Remote Control name is agm's rule (anfs/technical: anfs-technical), never mx's own
printf '{"space":"%s","harness":%s,"remote_control_name":"%s","status":"free"}\n' "$3" "$h" "$(tr '/A-Z' '-a-z' <<< "$3")"
exit 1
SH
  cat > "$T/bin/ppm" <<'SH'
#!/usr/bin/env bash
echo "ppm $*" >> "$FAKE/calls"
[[ "$*" == "list --all --meta harness --json" ]] || { echo "fake ppm: $*" >&2; exit 2; }
cat <<'JSON'
[{"package":"acme/other","status":null,"value":"{\"name\":\"other\",\"command\":\"other\"}"},
 {"package":"acme/acme","status":"installed","value":"{\"name\":\"acme\",\"command\":\"acme-agent\",\"start\":{\"remote_control\":[\"--rc\",\"{name}\",\"--title={name}\"],\"continue\":[\"--resume-last\"]}}"}]
JSON
SH
  cat > "$T/bin/ps" <<'SH'
#!/usr/bin/env bash
printf '%s %s\n' 30 1 300 30 500 1
SH
  # tmux: windows in $FAKE/tmux/windows (session id index name space harness remote, tab-
  # separated), panes in $FAKE/tmux/panes (pid id); every call in $FAKE/tmux.log
  cat > "$T/bin/tmux" <<'SH'
#!/usr/bin/env bash
W="$FAKE/tmux/windows" P="$FAKE/tmux/panes"
(IFS='|'; printf '%s\n' "$*") >> "$FAKE/tmux.log"
touch "$W" "$P"
next_id() { local n; n=$(cat "$FAKE/tmux/n" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$FAKE/tmux/n"; echo "@$n"; }
opt() { local want="$1" a; shift; while (( $# )); do [[ "$1" != "$want" ]] || { echo "$2"; return; }; shift; done; }
case "$1" in
  -V) echo "tmux 3.5a" ;;
  list-windows)
    [[ -s "$W" ]] || { echo "no server running on /fake" >&2; exit 1; }
    while IFS=$'\t' read -r s id i n sp h r; do printf '.%s\t.%s\t.%s\t.%s\t.%s\t.%s\t.%s\n' "$s" "$id" "$i" "$n" "$sp" "$h" "$r"; done < "$W" ;;
  list-panes) [[ -s "$W" ]] || exit 1; cat "$P" ;;
  new-session)
    s=$(opt -s "$@") n=$(opt -n "$@") id=$(next_id)
    printf '%s\t%s\t0\t%s\t\t\t\n' "$s" "$id" "$n" >> "$W"; echo "$id" ;;
  new-window)
    t=$(opt -t "$@") n=$(opt -n "$@") s="${t#=}" s="${s%:}" id=$(next_id)
    grep -q "^$s"$'\t' "$W" || { echo "can't find session: $s" >&2; exit 1; }
    i=$(awk -F'\t' -v s="$s" '$1 == s && $3 + 1 > m { m = $3 + 1 } END { print m + 0 }' "$W")
    printf '%s\t%s\t%s\t%s\t\t\t\n' "$s" "$id" "$i" "$n" >> "$W"; echo "$id" ;;
  set-option)
    id=$(opt -t "$@") k="$5" v="${6:-}" col=0
    case "$k" in @mx_space) col=5 ;; @mx_harness) col=6 ;; @mx_remote) col=7 ;; esac
    awk -F'\t' -v OFS='\t' -v id="$id" -v c="$col" -v v="$v" '$2 == id { $c = v } { print }' "$W" > "$W.new" && mv "$W.new" "$W" ;;
  kill-window)
    id=$(opt -t "$@"); awk -F'\t' -v id="$id" '$2 != id' "$W" > "$W.new" && mv "$W.new" "$W" ;;
  send-keys|select-window|switch-client|attach-session) ;;
  *) echo "fake tmux: $1" >&2; exit 1 ;;
esac
SH
  chmod +x "$T"/bin/*
}

mx() { timeout 60 "$TOOL" "$@" </dev/null; }

# A window there before mx runs: session id index name [space harness remote]
window() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "${5:-}" "${6:-}" "${7:-}" >> "$T/tmux/windows"; }
pane() { printf '%s\t%s\n' "$1" "$2" >> "$T/tmux/panes"; }

# The windows tmux has, a line each: session:index name space
windows() { awk -F'\t' '{ print $1 ":" $3 " " $4 " " $5 }' "$T/tmux/windows" 2>/dev/null; }

@test "help: bare, -h and --help within their sizes; create -h names the selection" {
  run mx
  [ "$status" -eq 0 ]
  (( ${#lines[@]} <= 15 ))
  run mx session create --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--continue"* && "$output" == *"--name"* && "$output" == *"--root"* && "$output" == *"-n, --dry-run"* ]]
  [ ! -e "$T/tmux.log" ]
}

@test "create lgat/: a session lgat, a window per installed space in its directory; not installed ones left out" {
  run mx session create lgat/
  [ "$status" -eq 0 ]
  [ "$(windows)" = $'lgat:0 lgat/next lgat/next\nlgat:1 lgat/orig lgat/orig' ]
  grep -qxF "new-session|-d|-P|-F|#{window_id}|-s|lgat|-n|lgat/next|-c|$S/lgat/next" "$T/tmux.log"
  grep -qxF "new-window|-d|-P|-F|#{window_id}|-t|=lgat:|-n|lgat/orig|-c|$S/lgat/orig" "$T/tmux.log"
  # the harness acme with Remote Control named by agm (coordinator show's remote_control_name), through its declaration
  grep -qxF "send-keys|-t|@1|-l|acme-agent --rc lgat-next --title=lgat-next" "$T/tmux.log"
  grep -qxF "set-option|-w|-t|@1|@mx_remote|lgat-next" "$T/tmux.log" || { cat "$T/tmux.log"; false; }
  grep -qxF "send-keys|-t|@1|Enter" "$T/tmux.log"
  # lgat/orig's coordinator harness is none: a shell, nothing sent
  ! grep -q "send-keys|-t|@2" "$T/tmux.log"
  [[ "$output" != *spikes* ]]
  # agm asked from /, a path read whole
  grep -qF "agm coordinator show lgat/next --json (in /)" "$T/calls"
}

@test "create: idempotent, the window there left alone and reported" {
  mx session create lgat/next
  : > "$T/tmux.log"
  run mx session create lgat/
  [ "$status" -eq 0 ]
  [[ "$output" == *"lgat/next"*keep*"its window is there: tmux lgat:0"* ]]
  [[ "$output" == *"lgat/orig"*create* ]]
  [ "$(grep -c '^new-' "$T/tmux.log")" -eq 1 ]
  grep -q "^new-window|.*|-n|lgat/orig|" "$T/tmux.log"
  # a window the person named by the space, in its organisation's session, is the space's too
  window cnfs @50 3 cnfs/technical
  run mx session create cnfs/technical
  [[ "$output" == *keep*"tmux cnfs:3"* ]]
}

@test "create: a live coordinator gets no second one, and where it is is said" {
  window anfs @40 2 bash
  pane 30 @40
  run mx session create anfs rws/technical
  [ "$status" -eq 0 ]
  [[ "$output" == *"anfs "*skip*"its coordinator is live: tmux anfs:2"* ]]
  [[ "$output" == *"rws/technical"*skip*"its coordinator is live: pid 500, not in tmux"* ]]
  ! grep -q '^new-' "$T/tmux.log"
}

@test "--name: that space in every organisation; --root: each organisation's top space" {
  run mx session create --name technical -n
  [ "$status" -eq 0 ]
  [[ "$output" == *"cnfs/technical"*create*plan* ]]
  [[ "$output" == *"rws/technical"*skip*live* ]]
  [[ "$output" != *lgat* ]]
  run mx session create --root -n
  [[ "$output" == *"anfs "*skip* && "$output" != *roteoh* && "$output" != *marketing* ]]
  run mx session create --name nope
  [ "$status" -eq 1 ]
  [[ "$output" == *"no organisation has an installed space 'nope'"* ]]
}

@test "selection: an unknown space, an organisation without its slash, a named one not installed" {
  run mx session create lgat/nope
  [ "$status" -eq 1 ]
  [[ "${lines[0]}" == "mx: no space 'lgat/nope'" ]]
  run mx session create lgat
  [ "$status" -eq 1 ]
  [[ "$output" == *"'lgat' is an organisation"* && "$output" == *"next: mx create lgat/"* ]]
  run mx session create lgat/spikes
  [ "$status" -eq 1 ]
  [[ "$output" == *"lgat/spikes"*refused*"wsm install lgat/spikes"* ]]
  run mx session create
  [ "$status" -eq 64 ]
  [ ! -e "$T/tmux.log" ] || ! grep -q '^new-' "$T/tmux.log"
}

@test "selection: a space id names its space (core's resolver, anfs-0zvi6)" {
  mkdir -p "$XDG_DATA_HOME/anfs/organizations/lgat/spaces/next"
  printf 'id: lgatnext01\n' > "$XDG_DATA_HOME/anfs/organizations/lgat/spaces/next/space.yml"
  run mx session create lgatnext01 -n
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"lgat/next"*create*plan* ]]
  run mx session create nopenope01 -n
  [ "$status" -eq 1 ]
}

@test "-n: the plan, nothing made" {
  run mx session create lgat/ -n
  [ "$status" -eq 0 ]
  [[ "$output" == *"lgat/next"*create*plan*"tmux lgat: acme-agent --rc lgat-next --title=lgat-next"* ]]
  [[ "$output" == *"nothing is changed (-n)"* ]]
  ! grep -q '^new-\|^send-keys' "$T/tmux.log"
  run mx session create lgat/ -n --json
  [ "$status" -eq 0 ]
  yq -p json -o json '.' <<< "$(head -1 <<< "$output")" >/dev/null
}

@test "--continue, ANFS_MX_HARNESS_ARGS, then what follows -- unchanged, each word quoted for the shell" {
  echo 'ANFS_MX_HARNESS_ARGS=--model big' > "$XDG_CONFIG_HOME/anfs/tools/mx/mx.local.env"
  run mx session create lgat/next --continue -- --dangerously-skip-permissions --append "two words" '$HOME'
  [ "$status" -eq 0 ]
  grep -qxF 'send-keys|-t|@1|-l|acme-agent --rc lgat-next --title=lgat-next --resume-last --model big --dangerously-skip-permissions --append two\ words \$HOME' "$T/tmux.log"
  # an option of the harness's before -- is a usage error
  run mx session create lgat/orig --dangerously-skip-permissions
  [ "$status" -eq 64 ]
}

@test "a harness no installed package is: refused, with what installs it" {
  FAKE_HARNESS=other run mx session create lgat/next
  [ "$status" -eq 1 ]
  [[ "$output" == *refused*"the harness other is not installed (ppm install acme/other)"* ]]
  FAKE_HARNESS=nope run mx session create lgat/next
  [[ "$output" == *refused*"no package declares the harness nope"* ]]
  ! grep -q '^new-' "$T/tmux.log"
}

@test "--continue for a harness that declares none: refused" {
  sed -i.bak 's/,\\"continue\\":\[\\"--resume-last\\"\]//' "$T/bin/ppm"
  run mx session create lgat/next --continue
  [ "$status" -eq 1 ]
  [[ "$output" == *refused*"declares no continue"* ]]
  ! grep -q '^new-' "$T/tmux.log"
}

@test "list: mx's windows and the live coordinators, in tmux or not; --json has where" {
  mx session create lgat/next
  window anfs @40 2 bash
  pane 30 @40
  window other @41 0 scratch
  run mx session list
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'lgat/next\tfree\tlgat:0\tacme\tlgat-next' ]
  [ "${lines[1]}" = $'anfs\tlive\tanfs:2\tacme\t-' ]
  [ "${lines[2]}" = $'rws/technical\tlive\t-\tacme\t-' ]
  (( ${#lines[@]} == 3 ))
  run mx session list --json
  [ "$(yq -p json -r '.[] | select(.space == "rws/technical") | .where' <<< "$output")" = "pid 500, not in tmux" ]
  [ "$(yq -p json -r '.[] | select(.space == "anfs") | .where' <<< "$output")" = "tmux anfs:2" ]
  # spaces named: those, a window or not
  run mx session list cnfs/technical lgat/spikes
  [ "${lines[0]}" = $'lgat/spikes\tnot installed\t-\t-\t-' ]
  [ "${lines[1]}" = $'cnfs/technical\texpired\t-\tacme\t-' ]
  (( ${#lines[@]} == 2 ))
}

@test "show: one space's coordinator; one not there is an error with next:" {
  mx session create lgat/next
  run mx session show lgat/next
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "Name: lgat/next" ]
  [ "${lines[1]}" = "Status: free" ]
  [ "${lines[2]}" = "Tmux: lgat:0" ]
  [[ "$output" == *"Remote control: lgat-next"* ]]
  run mx session show nope
  [ "$status" -eq 1 ]
  [ "${lines[1]}" = "next: mx list" ]
}

@test "remove: asks first, 77 without a terminal; -y kills the windows; -n kills none" {
  mx session create lgat/
  : > "$T/tmux.log"
  run mx session remove lgat/
  [ "$status" -eq 77 ]
  [[ "$output" == *"pass -y"* ]]
  ! grep -q '^kill-window' "$T/tmux.log"
  run mx session remove lgat/ -n
  [ "$status" -eq 0 ]
  [[ "$output" == *"lgat/next"*remove*plan* ]]
  ! grep -q '^kill-window' "$T/tmux.log"
  run mx session remove lgat/next -y
  [ "$status" -eq 0 ]
  grep -qx 'kill-window|-t|@1' "$T/tmux.log"
  [ "$(windows)" = "lgat:1 lgat/orig lgat/orig" ]
}

@test "attach: outside tmux tmux attach, the window selected; inside, switch-client" {
  mx session create lgat/
  : > "$T/tmux.log"
  run mx session attach lgat/orig
  [ "$status" -eq 0 ]
  [ "$(cat "$T/tmux.log")" = $'list-windows|-a|-F|.#{session_name}\t.#{window_id}\t.#{window_index}\t.#{window_name}\t.#{@mx_space}\t.#{@mx_harness}\t.#{@mx_remote}\nlist-panes|-a|-F|#{pane_pid}\t#{window_id}\nselect-window|-t|@2\nattach-session|-t|=lgat' ]
  : > "$T/tmux.log"
  TMUX=/fake,1,0 run mx session attach lgat/
  [ "$status" -eq 0 ]
  [ "$(tail -1 "$T/tmux.log")" = "switch-client|-t|=lgat" ]
  run mx session attach cnfs/technical
  [ "$status" -eq 1 ]
  [[ "$output" == *"next: mx session create cnfs/technical"* ]]
}

@test "completion: installed spaces and each organisation as <org>/; --name the names" {
  run "$TOOL" __complete session create ""
  [[ "$output" == *"lgat/next"* && "$output" == *"lgat/"* && "$output" == *"anfs/marketing"* ]]
  [[ "$output" != *"lgat/spikes"* ]]
  run "$TOOL" __complete session create --name ""
  [ "$output" = $'marketing\nnext\norig\ntechnical' ]
}
