# mx

Coordinator sessions in tmux: one tmux session per organisation (named by it), a window per
space (named by its path), started in the space's directory and running the space's coordinator
harness with Remote Control named by the space.

```bash
mx session create lgat/                      # every lgat space
mx session create --name technical           # <org>/technical, in every organisation
mx session create --root                     # each organisation's top space
mx session create lgat/next --continue -- --dangerously-skip-permissions
mx session list                              # SPACE STATUS SESSION HARNESS REMOTE
mx session show lgat/next                    # one space's: its window, lease, harness
mx session attach lgat                       # the session (lgat/next: that window selected)
mx session remove lgat/next                  # kill its window (asks; -y does not)
```

`session` is the tool's noun, so `mx create`, `mx ls`, `mx attach` and `mx rm` are the same commands.

## Choosing spaces

- `lgat/`: every installed space of the organisation lgat; `lgat/next`: that one; `anfs`: the
  organisation's top space. A space named one by one that is not installed is refused, with
  `wsm install <space>`; an organisation's, `--name`'s and `--root`'s are only the installed ones.
- `--name technical`: `<org>/technical` in every organisation that has it installed.
- `--root`: each organisation's top space (a space whose path has no `/`).
- Completion offers the installed spaces and each organisation as `<org>/`.

mx asks wsm for the spaces (`wsm ls --space all --json`: each one's state, `dir` and coordinator
lease) and never reads `machine.yml` or another tool's files.

## What a window runs

The space's coordinator harness as agm names it (`agm coordinator show <space> --json`, asked from `/`
so a path is read whole), started as its package declares in `meta.harness` (read through `ppm
list --all --meta harness --json`): `command`, then `start.remote_control` (Remote Control named
`{name}`: agm's name for the space, its `remote_control_name`, the path with its slashes as `-`), then `start.continue` under `--continue`, then `ANFS_MX_HARNESS_ARGS`, then
everything after `--`, unchanged. mx names no harness: anfs/claude's declaration is

```yaml
meta:
  harness:
    command: claude
    start:
      remote_control: [--remote-control, "{name}", -n, "{name}"]
      continue: [--continue]
```

so `mx create lgat/next --continue -- --dangerously-skip-permissions` types `claude
--remote-control lgat-next -n lgat-next --continue --dangerously-skip-permissions` in the window.
The line is typed into the window's shell (tmux `send-keys -l`, each word quoted for the shell), so
the shell's PATH finds the harness and the window stays a shell when it exits. A space whose
coordinator harness is none gets a shell; a harness not installed, or `--continue` for one that
declares no `continue`, is refused for that space.

- **Idempotent:** a space that has a window (one mx made, marked `@mx_space`, or one named by the
  space in its organisation's session) is left alone and reported (`keep`).
- **A live coordinator** (wsm's lease: `live`) gets no second one: `create` skips the space and
  says where it is (`tmux anfs:2`, or `pid 123, not in tmux`).
- `-n` prints the plan: each space's window and its command line, nothing made.

These agents are tmux's, not agm's session host's (herdr-core): agm sees their lease (the harness's
start hook claims the space's coordinator), not their terminal; `agm session attach` does not reach
them, `mx session attach` does.

## list, show, attach, remove

- `list` merges tmux's windows (`tmux list-windows -a`) with the spaces' coordinators: SPACE,
  STATUS (the lease as wsm says it: live, expired, dead; free when none holds it), SESSION (the
  tmux session and window, `lgat:2`), HARNESS and REMOTE (the Remote Control name). A space with a
  live coordinator outside mx's windows shows too, with where it runs (`--json`'s `where`). With
  spaces named, those, a window or not.
- `attach <org|space>` selects the space's window and attaches (outside tmux, `tmux attach`) or
  switches this client (inside tmux).
- `remove <space|org/>` kills the windows (an organisation's last takes its session with it),
  after asking; `-y` does not ask, and without a terminal it needs `-y` (77). `-n` prints them.

## Settings

`~/.config/anfs/tools/mx/mx.env` documents each; this machine's values go in `mx.local.env` beside
it (`mx config set ANFS_MX_HARNESS_ARGS=--dangerously-skip-permissions`).

- `ANFS_MX_HARNESS_ARGS`: words put before what follows `--` in every window's command line (split at
  spaces).

## Tests

    bats packages/mx/tests </dev/null

A temp HOME; wsm, agm, ppm, ps and tmux are fakes first on PATH (tmux keeps its windows in a file
and records its argv), so no tmux server is reached and no harness runs.
