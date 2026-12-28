# firstmate

[Firstmate](https://github.com/kunchenguid/firstmate) is an "agent distro". You talk to one
coding agent, the *first mate*. It turns your intent into tasks, dispatches crewmate agents into
isolated git worktrees, supervises them, and reports back. Merges and destructive actions wait
for your word. This package runs it on the **herdr** backend. The reasons for that choice are in
the anfs document store's `notes/orchestrators-eval.md`.

## What it installs

| Piece | How |
|---|---|
| Firstmate repo at `meta.firstmate.ref` | `install.sh` clones it into `~/.local/share/anfs/tools/firstmate/repo`, detached at that ref |
| herdr (the TUI), claude, node, git + gh, python | `depends:` (`herdr-tui`, `claude`, `node`, `git`, `python`) |
| treehouse, no-mistakes | mise `github:` backend (`firstmate.toml`) |
| tasks-axi, quota-axi, gh-axi, chrome-devtools-axi, chrome-devtools-mcp | mise `npm:` backend (`firstmate.toml`) |
| Chrome for Testing at `meta.firstmate.chrome`, chrome-devtools-axi's browser | `install.sh`, with `@puppeteer/browsers` at `meta.firstmate.browsers`, into `~/.local/share/anfs/tools/firstmate/browsers` |
| jq; perl + shasum on Linux | `brew:` / `system:` (no ppm package exists for them) |
| `firstmate` launcher | `~/.local/bin/firstmate` |

The axi tools' own `setup hooks` step is **deliberately not run**, because it writes global
agent-harness hooks. `lavish-axi` (optional HTML presentation boards) is left out.

## chrome-devtools-axi's browser

The crew checks pages with chrome-devtools-axi, which by default launches the installed Google
Chrome headless. On macOS every such launch that is killed rather than quit leaves a ~2 GB
`code_sign_clone` of Chrome in `$TMPDIR/../X/com.google.Chrome.code_sign_clone` (anfs-g00vb).
Chrome for Testing makes none, so this package points chrome-devtools-axi at a pinned one:

- `install.sh` fetches Chrome for Testing at `meta.firstmate.chrome` (`npx
  @puppeteer/browsers@<meta.firstmate.browsers> install chrome@<ver>`), prunes other versions, and
  writes its path to `~/.local/share/anfs/tools/firstmate/browser.env` as
  `CHROME_DEVTOOLS_AXI_EXECUTABLE_PATH` (chrome-devtools-mcp's `--executablePath`).
- `firstmate.toml`'s `[env]` reads that file (`_.file`), so every mise shell and shim has it, and
  sets `CHROME_DEVTOOLS_AXI_IDLE_TIMEOUT_MS=900000`: a bridge nobody stopped quits itself, and its
  browser, after 15 minutes without a command.
- chrome-devtools-mcp is pinned in `firstmate.toml`; chrome-devtools-axi uses the one on `PATH`
  instead of `npx -y chrome-devtools-mcp@latest`.
- `firstmate doctor` fails when there is no browser; `ppm remove` stops the bridge and deletes the
  browser with the rest of `~/.local/share/anfs/tools/firstmate`.

To move Chrome for Testing, change `meta.firstmate.chrome` (a version from
[the dashboard](https://googlechromelabs.github.io/chrome-for-testing/)) and run `ppm install
anfs/firstmate`. On Linux, Chrome for Testing needs the libraries Chrome does (libnss3 and the
rest); they are not installed here.

## Use

```sh
firstmate doctor                      # tools, herdr, Claude auth
firstmate project add "$(wsm path x)/repo" # or a wsm space name; local-only
firstmate up                          # herdr session "firstmate", first mate in workspace "captain"
firstmate note docs/spec.md           # hand it a document
firstmate prompt "status?"            # or just type in the captain pane
firstmate status                      # agents and task states
firstmate down                        # stops the whole session: first mate, crew, supervisor
```

`firstmate up` writes one thing outside its own directories, on purpose: Claude Code's trust
for the repo (`projects.<root>.hasTrustDialogAccepted` in `~/.claude.json`, `trust_root`), since
`--dangerously-skip-permissions` does not skip that dialog. It is Claude Code's file, mostly its
state; nothing else of it is touched.

Operator state (backlog, briefs, reports, task state) lives in `_FM_HOME`, which defaults to
`~/.local/share/anfs/tools/firstmate/home`. `ppm remove anfs/firstmate` deletes it along with the repo.

Every agent pane inherits the herdr server's environment, so the server starts with an
allowlisted one. The panes get the `PATH` of the shell that ran `firstmate up`, plus `HOME`,
`USER`, `SHELL`, `TERM`, `LANG`, `TMPDIR`, `_FM_HOME`, the XDG dirs, `CLAUDE_CODE_OAUTH_TOKEN`,
`ANTHROPIC_API_KEY` and `DISABLE_AUTOUPDATER`. Nothing else is passed through, so a parent
harness's variables (e.g. `CLAUDE_CODE_*` when started from inside Claude Code) do not leak.

## Upgrading Firstmate

Change `meta.firstmate.ref` in `package.yml` to a newer commit and run `ppm install anfs/firstmate`.
The checkout moves to the new ref. Firstmate moves fast, so pinning keeps upgrades deliberate.
herdr comes from brew and is not pinned. Chrome for Testing, chrome-devtools-axi and
chrome-devtools-mcp are pinned the same way (above). The `factory-e2e` unit (the anfs document store's `units/factory-e2e.md`) catches
drift between the two.
