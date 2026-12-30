---
name: vsm
description: "Secrets in anfs - how a tool gets a token or key through vsm and fnox (1Password, Bitwarden) by declaring it, never reading it; what an agent may and may not do with a secret (never read, print, copy or ask for a value; creating, rotating or deleting a secret, vault or login is the person's); how a tool's code passes a secret on (anfs_run_masked), how a container's comes from its .env.schema (pcm), and what to check when a secret is missing. Use when a tool or service needs a token, API key or password, when a command says a secret did not resolve or is missing, when writing or reviewing code that takes a secret, or when asked where a secret comes from; not for designing a vsm backend plugin (anfs/vsm's README, Plugins) nor for a container's schema in full (pcm-containers)."
---

# Secrets in anfs (vsm, fnox)

A secret is declared, never read. A package says which variables a command reads; the person's
values file says where each value lives (a reference into a vault, never the value); fnox fetches
it when the command runs and hands it to that command alone. `printenv GH_TOKEN` in a shell is
empty, yet `gh` is signed in.

- **fnox** resolves and caches values (its daemon, in memory) and wraps the declared commands.
- **vsm** keeps the person's accounts, vaults and items, and writes fnox's providers
  (`~/.local/state/fnox/imports.d/vsm.toml`) and the values file's entries.
- **Backends** are plugins: anfs/1password (`op`; `opm`, deprecated, for the scopes it already
  manages) and anfs/bitwarden (`bw`, through the `bitwarden` tool's session).

## The rules (absolute)

- Never read, print, copy, log or ask for a secret's value, not even its length; never paste one
  into a file, a message, an item or a commit. A person who offers one: tell them where it goes
  (the command below), do not take it.
- Never run what resolves or shows a value: `fnox get`, `fnox list -V`, `fnox env`, `fnox export`,
  `fnox edit`, `fnox exec ... printenv`, `op read`, `op item get`, `bw get`. Never open `.env`,
  `local.env` or credential files.
- Never write the keychain (`security`, libsecret) or a password manager (`op`, `bw`, `fnox set`).
- Creating, rotating, moving or deleting a secret, an item, a vault, a service account or a login
  is the person's: an ask with the exact command and a `Rec:`, never run. That is `vsm setup`,
  `vsm vault create|apply|stamp|import`, `vsm item create|mv`, `vsm secret create`, `opm
  create|rotate|remove|init`, `bitwarden login|logout|unlock|lock|apikey`.
- Working secrets never live in a Private or Personal vault (a service account cannot read them;
  `vsm installation validate` fails it).

What an agent may run (names and states, never a value): `vsm secret ls`, `vsm item ls` (field
names only), `vsm vault ls`, `vsm account ls`, `vsm status`, `vsm validate`, `vsm installation
validate`, `fnox list` (no `-V`), `fnox list --sources`, `fnox config-files`, `bitwarden status`,
`opm status <scope>`, `cat ~/.local/state/fnox/wraps`, and every command's `-h`. Those that ask a
backend may ask the person to unlock it; that is theirs to do.

## Giving a tool its secret

1. **Declare** what the command reads in its package's `package.yml`; anfs/fnox wraps it after the
   next `ppm install` (and a new shell):

   ```yaml
   meta:
     fnox:
       wrap:
         gh: [GH_TOKEN]
   ```

   List every variable the command can read; one with no value costs nothing. A variable is
   `[A-Z_][A-Z0-9_]*`, no `__`. A package never calls `fnox_wrap` itself: it declares.
2. **The value** is the person's: an ask, for example `vsm secret create GH_TOKEN --item github
   --field token` (an item they have), or `vsm secret create OPENAI_API_KEY --vault <vault>` (a new
   item, the value at a hidden prompt). It writes one line in their values file,
   `~/.config/fnox/secrets.toml` in their source's `packages/fnox`, and says what to commit.
3. **One command's own value**: `--for <cmd>` writes `<CMD>__NAME` (`PI__ANTHROPIC_API_KEY`), which
   that command alone gets as `NAME`. A project's `fnox.toml` wins over the person's file inside it.

## Passing a secret on, in a tool's code

- A secret is never an argument: argv is world-readable (`ps`) and anfs logs record command lines.
  Pass it in the environment, on stdin or a file descriptor; pass only names and references in
  argv.
- A command given a secret runs as `anfs_run_masked VAR... -- <cmd>...` (core's `lib/anfs/mask.sh`,
  loaded with cli.sh): its stdout and stderr show `<VAR>` for the value (also URL-encoded;
  `--base64` too). Under a run: `anfs_run <label> -- anfs_run_masked VAR... -- <cmd>`. Text already
  held: `... | anfs_mask VAR...`. Never mask with sed, grep or awk (the value lands in their argv).
  A value under 8 characters is not masked. The MUST is the anfs-tool skill's; review checks it.
- Secrets a tool fetches and keeps are STATE, mode 0600 in a 0700 directory.
- A script (no interactive shell, so no wrapper) fetches its own through the generated config,
  as anfs/git's `install.sh` does:

  ```bash
  ANFS_CLI_SHELL='' "$BASH" --norc --noprofile -c \
    '. "$1" && exec fnox --if-missing error get GH_TOKEN' _ "$XDG_CONFIG_HOME/sh/20-tools/fnox.sh"
  ```

- Core never uses fnox: core code takes the environment's value, else `$ANFS_SECRETS_CMD get
  <name>` (core's notify). Tests use a fake secrets command or a stub backend, never a real key.

## A container's secret (pcm)

A container declares each secret in its `.env.schema` (varlock), `# @required @sensitive` (or
`@optional @sensitive`) above `NAME=default`, the default a dev-only value marked insecure. The real
value comes from the environment, then `~/.config/anfs/tools/pcm/containers/<name>/local.env`
(the person's; never a `.env` in a clone), then the default. A `fnox.toml` in the resource
directory or `$ANFS_PCM_CONFIG_HOME` makes pcm run each call under `fnox exec`, so its references
resolve first. `pcm show <name>` lists `secrets` by name only. A bind hook's output is secrets:
never echo it or pass it as an argument. The pcm-containers skill has the schema in full.

## When a secret is missing

Read what the tool said: it names the command that fixes it. Run only the read-only checks above,
then tell the person what is missing and the command, as an ask.

| Says | Check, then the person's command |
| --- | --- |
| `fnox: NAME did not resolve; cmd runs without it` | person: `fnox check` (it resolves; a locked 1Password, a moved item); `bitwarden status` for Bitwarden (person: `bitwarden unlock`) |
| runs without it, no warning | `vsm secret ls`, `fnox list`: nothing declares NAME; person: `vsm secret create NAME ...` |
| `vsm secret ls` STATUS `missing` / `unwrapped` / `shadowed` / `unchecked` | the item or vault is gone; no package declares it (`meta.fnox.wrap`); another definition wins (`fnox list --sources`); the vault is not declared (`vsm validate`) |
| the command is not wrapped (`type gh` is no function) | `cat ~/.local/state/fnox/wraps`: not listed, the package lacks the declaration or `ppm install -f <pkg>`; listed, a new shell |
| `no NAME (set ANFS_SECRETS_CMD ...)` | core's: the environment or `ANFS_SECRETS_CMD` lacks it; the person's |
| the value changed but the old one is used | fnox's cache; person: `fnox daemon clear` |
| on a remote host | only `OP_SERVICE_ACCOUNT_TOKEN` crosses ssh, from a directory `opm init` set up; a Private vault resolves on the workstation only |

Never work around a missing secret (a hard-coded value, an export in a shell file, a copied
value): it is a stop, and the person's.
