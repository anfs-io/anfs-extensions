# Shared setup for anfs/claude's tests: the adapter (hook) and the settings writer (settings).
#
# Both source core's libraries and the hook runs core's agm (agm __listen), so the tests need a core
# checkout: ANFS_TEST_LIB's (stack's convention: a core checkout's distro/lib/anfs), else the core checkout beside
# this stack one (a job's worktrees, or the anfs space's links), else the installed libraries' source.
# Every test runs the package's scripts linked into a HOME in the per-test temp directory, as ppm
# links them, with every XDG_* directory, the anfs and wsm homes and ANFS_ANFSD_STATE_HOME inside it
# (so the organisations' root, XDG's: ORGS, an organisation's spaces ORGS/<org>/spaces); claude_guard fails the test if any would still resolve
# outside it.
# PATH holds the stubs, bash's, yq's and jq's directories and the system's; no real claude runs.

# not <command> [args...]: succeeds when the command fails. A bare `! command` fails a test only as
# its last line (bash's errexit ignores a negated command); a call to not fails it anywhere.
not() { ! "$@"; }

# The home this test was started with, before claude_setup moves it
_CLAUDE_REAL_HOME="${_CLAUDE_REAL_HOME:-$HOME}"

# Fail unless anfs's, wsm's and anfsd's directories, as paths.sh resolves them in
# this environment, are inside the test's temp directory (and so not under the real home)
claude_guard() {
  local tmp out d
  tmp=$(cd -P "$BATS_TEST_TMPDIR" && pwd -P)
  out=$(bash -c 'source "$HOME/.anfs-lib/paths.sh"
    printf "%s\n" "$ANFS_STATE_HOME" "$ANFS_CONFIG_HOME" "$ANFS_DATA_HOME" "$ANFS_CACHE_HOME" "$_ANFS_SOURCES_DIR" \
      "${ANFS_WSM_STATE_HOME:-$XDG_STATE_HOME/anfs/tools/wsm}" "${ANFS_WSM_CONFIG_HOME:-$XDG_CONFIG_HOME/anfs/tools/wsm}" "$ANFS_DATA_HOME/organizations" \
      "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" \
      "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "${XDG_RUNTIME_DIR:-}" "${ANFS_ANFSD_STATE_HOME:-$XDG_STATE_HOME/anfs/tools/anfsd}" "$HOME"') ||
    { echo "claude_guard: paths.sh failed" >&2; return 1; }
  while IFS= read -r d; do
    [[ -n "$d" ]] || continue
    if [[ ( "$d" != "$tmp"/* && "$d" != "$BATS_TEST_TMPDIR"/* ) || "$d" == "$_CLAUDE_REAL_HOME"/* ]]; then
      echo "claude_guard: $d is outside the test's temp directory: refusing to run" >&2
      return 1
    fi
  done <<< "$out"
}

claude_setup() {
  local lib="${ANFS_TEST_LIB:-}" beside="$BATS_TEST_DIRNAME/../../../../kernel/distro/lib/anfs"
  if [[ -z "$lib" ]]; then
    if [[ -f "$beside/lease.sh" ]]; then lib="$beside"; else lib="${ANFS_LIB:-$(a=$(command -v anfs) && a=$(readlink -f "$a") && echo "${a%/*/*}/lib/anfs")}"; fi
  fi
  [[ -f "$lib/lease.sh" ]] || skip "anfs's libraries are not at $lib"
  lib=$(cd -P "$lib" && pwd -P)
  # <core>/distro/lib/anfs
  CORE=$(cd -P "$lib/../../.." && pwd -P)
  WSM="$CORE/packages/wsm/home/.local/bin/wsm"
  [[ -x "$WSM" ]] || skip "no core checkout around $lib (its wsm)"
  PKG=$(cd -P "$BATS_TEST_DIRNAME/.." && pwd -P)
  SET="$PKG/home/.local/lib/wsm.d/claude/settings"
  mkdir -p "$BATS_TEST_TMPDIR/home" "$BATS_TEST_TMPDIR/state" "$BATS_TEST_TMPDIR/bin"
  # BATS_TEST_TMPDIR sits under /var on macOS, a symlink to /private/var; wsm canonicalizes the
  # targets it stores, so HOME has to be canonical too or nothing compares equal
  HOME=$(cd "$BATS_TEST_TMPDIR/home" && pwd -P)
  XDG_STATE_HOME=$(cd "$BATS_TEST_TMPDIR/state" && pwd -P)
  XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_CACHE_HOME="$HOME/.cache"
  XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/run"
  mkdir -p -m 700 "$XDG_RUNTIME_DIR"
  ANFS_CONFIG_HOME="$XDG_CONFIG_HOME/anfs" ANFS_DATA_HOME="$XDG_DATA_HOME/anfs"
  ANFS_CACHE_HOME="$XDG_CACHE_HOME/anfs" ANFS_STATE_HOME="$XDG_STATE_HOME/anfs"
  ANFS_WSM_CONFIG_HOME="$XDG_CONFIG_HOME/anfs/tools/wsm" ANFS_WSM_DATA_HOME="$XDG_DATA_HOME/anfs/tools/wsm"
  ANFS_WSM_CACHE_HOME="$XDG_CACHE_HOME/anfs/tools/wsm" ANFS_WSM_STATE_HOME="$XDG_STATE_HOME/anfs/tools/wsm"
  # anfsd's STATE: the summary of what waits the hook reads (agm message count)
  ANFS_ANFSD_STATE_HOME="$XDG_STATE_HOME/anfs/tools/anfsd" ANFS_ANFSD_CONFIG_HOME="$XDG_CONFIG_HOME/anfs/tools/anfsd"
  unset ANFS_JOB _ANFS_JOB_SAID  # a person's ANFS_JOB never reaches a test (lib/anfs/job.sh)
  # Nothing of the session running the tests: no run's spool, no run, no claimed actor (ANFS_ACTOR),
  # no Claude Code (CLAUDE*), no machine default for agent sessions (ANFS_WSM_ANFS)
  unset ANFS_EVENT_SPOOL_DIR ANFS_RUN ANFS_ACTOR ANFS_SPACE AI_AGENT _ANFS_TEST _ANFS_LEASE_NOW "${!CLAUDE@}"
  unset ANFS_AGM_COORDINATOR ANFS_AGM_MESSAGE_HINT ANFS_WSM_ANFS ANFS_DEBUG ANFS_JSON
  # the organisations' root, as wsm and the hook find it (core's anfs_space_dir: a space <org>/<rest>
  # is ORGS/<org>/spaces/<rest>; anfs-384f5)
  ORGS="$ANFS_DATA_HOME/organizations"
  export HOME XDG_STATE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_RUNTIME_DIR ORGS
  export ANFS_CONFIG_HOME ANFS_DATA_HOME ANFS_CACHE_HOME ANFS_STATE_HOME
  export ANFS_WSM_CONFIG_HOME ANFS_WSM_DATA_HOME ANFS_WSM_CACHE_HOME ANFS_WSM_STATE_HOME ANFS_ANFSD_STATE_HOME ANFS_ANFSD_CONFIG_HOME
  export ANFS_LOG=off   # no log file from tests (lib/anfs/log.sh)
  export ANFS_EVENT_LOG=off   # no event log either (lib/anfs/events.sh); a test about events turns it on
  export _ANFS_MACHINE_DEFAULT=   # no tool's default list: only the sources a test lists (mksource)
  # What ppm links: core's libraries and wsm, this package's lib/wsm.d/claude (one link each)
  mkdir -p "$HOME/.local/lib/wsm.d" "$HOME/.local/bin"
  ln -s "$lib" "$HOME/.anfs-lib"
  export ANFS_LIB="$(cd -P "$HOME/.anfs-lib" && pwd)"
  ln -s "$PKG/home/.local/lib/wsm.d/claude" "$HOME/.local/lib/wsm.d/claude"
  ln -s "$WSM" "$HOME/.local/bin/wsm"
  # agm (agm message count, the messages line's: anfsd's summary as agm's watch keeps it), its
  # library and settings, and the bus definitions (anfs/nats's)
  mkdir -p "$HOME/.local/lib/anfs.d" "$XDG_CONFIG_HOME/anfs/tools/agm"
  ln -s "$CORE/packages/agm/home/.local/bin/agm" "$HOME/.local/bin/agm"
  mkdir -p "$HOME/.local/lib/anfs/tools"
  ln -s "$CORE/packages/agm/home/.local/lib/anfs/tools/agm" "$HOME/.local/lib/anfs/tools/agm"
  ln -s "$CORE/packages/agm/home/.config/anfs/tools/agm/agm.env" "$XDG_CONFIG_HOME/anfs/tools/agm/agm.env"
  ln -s "$CORE/packages/nats/home/.local/lib/anfs.d/nats" "$HOME/.local/lib/anfs.d/nats"
  HOOK="$HOME/.local/lib/wsm.d/claude/hook"
  export HOOK
  PATH="$BATS_TEST_TMPDIR/bin:$(dirname "$(command -v bash)"):$(dirname "$(command -v yq)"):$(dirname "$(command -v jq)"):/usr/bin:/bin:/usr/sbin:/sbin"
  export PATH
  claude_guard || return 1
  claude_actor "$lib"
  cd "$HOME" || return 1
}

# Who acts in Claude Code's commands: this package's meta.actor, into core's actors cache as
# actors.sh writes it from what ppm lists (lib/anfs/actors.sh; the test HOME has no source, so
# ppm lists nothing). Nothing with a core that has no actors.sh.
claude_actor() {
  [[ -f "$1/actors.sh" ]] || return 0
  mkdir -p "$ANFS_STATE_HOME/actors"
  # shellcheck source=/dev/null
  (source "$1/actors.sh"
    yq -o json -I0 '[{"package": "anfs/claude", "value": (.meta.actor | to_json(0))}]' "$PKG/package.yml" |
      yq -p json -r "$_ANFS_ACTORS_EXPR") > "$ANFS_STATE_HOME/actors/declared"
}

wsm() { "$WSM" "$@"; }

# An organisation <org> whose default source is a local directory: listed in the test HOME's
# machine.yml (the machine's list; resolve: auto, so a bare name reaches it) and linked at
# sources/<org>/anfs, where anfs source pull links a local path. Prints its path.
# Usage: mksource <org>
mksource() {
  local dir="$BATS_TEST_TMPDIR/srcs/$1" list="$HOME/.config/anfs/machine.yml"
  mkdir -p "$dir/spaces" "$HOME/.config/anfs" "$HOME/.local/share/anfs/sources/$1"
  ln -sfn "$dir" "$HOME/.local/share/anfs/sources/$1/anfs"
  [[ -f "$list" ]] || printf 'organizations: {}\n' > "$list"
  K="$1" U="$dir" yq -i '.organizations[strenv(K)] = {"resolve": "auto", "sources": {"anfs": {"origin": strenv(U)}}} | .organizations[strenv(K)].sources.anfs style="flow"' "$list"
  printf '%s\n' "$dir"
}

# Write a space resource, <source>/spaces/<path>/space.yml, from stdin. It gets a fresh id: line
# first, as wsm create writes one, unless the body has one or NOID=1.
# Usage: space_def <source> [path]  < body
space_def() {
  local d="$BATS_TEST_TMPDIR/srcs/$1/spaces${2:+/$2}" body id
  mkdir -p "$d"
  body=$(cat)
  if [[ "${NOID:-}" != 1 ]] && ! grep -q '^id:' <<< "$body"; then
    id=$(LC_ALL=C tr -dc 'a-z2-7' < /dev/urandom | head -c 10 || true)
    body="id: $id"$'\n'"$body"
  fi
  printf '%s\n' "$body" > "$d/space.yml"
}
