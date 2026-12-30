# pim, the Personal Infrastructure Manager

Infrastructure made outside this machine by OpenTofu, from blueprints (the design: anfs-io/docs
anfs-mnbg; the first build: anfs-w6lbp; the unit: units/deploy.md). cim builds a site's cluster;
pim provisions into it, and into clouds.

| Noun | Is | Lives |
| --- | --- | --- |
| Blueprint | a contract (`blueprint.yml`) beside one implementation folder per provider | `blueprints/<name>/` in a source: a kind of the kinds register (package.yml meta: kinds), `<org>/<name>` |
| Target | a place and how to reach it: provider, account, config, inputs, credential references; where its deployments' state lives (`state:`) | `targets/<name>/target.yml`: a kind of the kinds register (package.yml meta: kinds) |
| Deployment | a blueprint applied to a target with values | `deployments/<name>.yml` in a space's repository (wsm), `<space>/<name>` |

Writing a blueprint: the `pim-blueprints` skill (anfs/extensions' skills/).

## Commands

| Command | Does |
| --- | --- |
| `pim list\|show\|path\|cd` | the blueprints (pim's first kind: `pim blueprint list` is the same), each with its implementations; one's contract; its directory |
| `pim validate [<blueprint>\|<dir>...]` | each implementation against its contract (read by `tofu show -json -module`: static, no init, no network; the pinned OpenTofu only when installed, else a skip row), in the validate group's rows (THING RULE STATUS DETAIL), exit 1 on a fail, `--strict` on a warn; `--staged` the blueprints git's index changes (the pre-commit hook's) |
| `pim target list\|show` | the targets; credentials by name only |
| `pim deployment list\|show` | the deployments in the spaces' repositories; STATUS `validated`, `waiting`, `planned`, `applied`, `failed` |
| `pim deployment apply -n [<deployment>...]` | the plan, dependencies first: root module and `terraform.tfvars.json`, `tofu init`, `tofu validate`, then `tofu plan -out` when the target's credentials resolve; nothing applied. One whose target's credentials do not resolve is refused (stopped before planning), one whose reference has no outputs yet too (waiting; no placeholder): exit 1 |
| `pim deployment apply [-y] [<deployment>...]` | the saved plans as they are, the plan of it first (rows of THING CHANGE STATUS DETAIL), then the question; refused when there is no saved plan, or the blueprint or a reference's outputs moved since |

## Where things are

| What | Where |
| --- | --- |
| A deployment's state and runs | `~/.local/state/anfs/tools/pim/<org>/<space path>/<name>/`: `main.tf`, `terraform.tfvars.json`, `record.yml`, `plan.tfplan`, `terraform.tfstate` (local state), `outputs.json` (0600), `logs/` (folder 0700) |
| A deployment's state, its target's `state:` given | the backend (`s3`, R2 too), key `<org>/<space path>/<name>/terraform.tfstate`: no `terraform.tfstate` in the run folder |
| The run lock (the machine's) | `~/.local/state/anfs/tools/pim/run.lock` |
| Providers | `~/.cache/anfs/tools/pim/plugins` (`TF_PLUGIN_CACHE_DIR`) |
| OpenTofu | `mise x opentofu@1.13.9` (`lib/anfs/tools/pim/tofu.sh`'s pin, cim's) |
| Settings | `~/.config/anfs/tools/pim/pim.env`: `ANFS_PIM_RESOLVER` |

**Credentials** are the target's (and its state's): references, resolved for the one tofu
process, exported in its subshell alone and masked in its log. By default fnox resolves them,
every reference of one run in one call (`fnox -c <config> export -f json`: one Touch ID), from a
private config of references only, removed after; a reference's scheme names its secrets manager
(`op://` is fnox's 1Password provider). `ANFS_PIM_RESOLVER` names another command (given one
reference, printing its value). A reference that does not resolve, or no fnox: `pim deployment
apply -n` writes and validates, and says it stopped before planning, and why.

**State** is local unless the target says where (its `state:`): `backend: s3` (OpenTofu's s3
backend, R2 too), `config:` its arguments (never a secret; `key` is pim's, one per deployment),
`credentials:` the backend's environment by reference, resolved with the provider's. The plan
inits without the backend (`-backend=false`) to validate, and with it once its credentials
resolve; a backend changed since is tofu's refusal (never `-reconfigure`). A local state under a
target that keeps state elsewhere is refused: pim never moves state (`tofu init -migrate-state`
in the run folder, by hand). Encryption of state: anfs-f1fr3.

**Imports** adopt what exists, never make it again (anfs-cifms): a deployment's `imports:`,
`{<resource address in its implementation>: <provider id>}` (`cloudflare_zone.this: <zone id>`;
each implementation's main.tf says its ids), is an `import` block each in the root module. The
plan's row says what the saved plan does (`N to import, N to add, N to change, N to destroy`);
one that would replace what it imports (a live resource destroyed and made again) is refused, no
plan saved. Once applied an import is a no-op (the resource is in the state): dropping it from
the file is tidy, not needed.

## The resource standard

1 one folder per resource (blueprints, targets); 2 source priority (core's catalog); 3 `from:`
none; 4 install by address: none (read in place); 5 live links: read in place, never copied; 6 a
skill: `pim-blueprints`.

## Tests

`ANFS_TEST_LIB=<kernel checkout>/distro/lib/anfs timeout 900 bats tests/pim.bats </dev/null`:
a temp HOME, a fake wsm, a fake resolver and a fake fnox (first on PATH: the real one is never run); OpenTofu for real (the registry for init), and each
implementation's `tests/` suite (`tofu test` on a mock provider: the `pim-blueprints` skill).
