---
name: pim-blueprints
description: "Create or edit pim blueprints, targets and deployments — a blueprint's contract (blueprints/<name>/blueprint.yml: description, categories, inputs, outputs) and its implementations (one OpenTofu folder per provider beside it), the source's blueprints/categories.yml, a target (targets/<name>/target.yml: provider, account, config, inputs, credential references, where state lives) and a deployment (deployments/<name>.yml in a space's repository: blueprint, target, inputs, imports). Use when the user wants infrastructure made outside this machine by OpenTofu as a reusable recipe (a DNS zone or record, a static site, later VMs and clouds), a new provider for an existing blueprint, a new account to deploy into, a deployment wired to another's outputs, to adopt what exists (imports), to list, show or plan deployments (`pim deployment apply -n`; applying is the person's), or to make `pim validate` pass."
---

# pim blueprints

pim, the Personal Infrastructure Manager, provisions infrastructure outside this machine with
OpenTofu. Three nouns:

| Noun | Is | Lives |
| --- | --- | --- |
| Blueprint | a kind of infrastructure worth naming: a contract and its implementations | `blueprints/<name>/` in a source (catalog: `<org>/<name>`) |
| Target | a place (an account) and how to reach it | `targets/<name>/target.yml` in an organisation's source |
| Deployment | a blueprint applied to a target with values | `deployments/<name>.yml` in a repository of a space |

## A blueprint

```
blueprints/
  categories.yml           # the source's own categories: name -> what it holds
  static-site/
    blueprint.yml          # the contract
    cloudflare/main.tf     # an implementation: ordinary OpenTofu, one folder per provider
    digitalocean/main.tf
```

A blueprint names the categories of its source's `categories.yml` and of every source below it
(anfs's `dns`, `network`, `web` for any organisation on anfs), never those of another
organisation beside it. So a source writes a `categories.yml` only for the names none below it
has (`compute`), and uses the lower name where one fits, never a second word for it.

Name the blueprint for the kind of thing (`static-site`, `dns-record`), never for a provider: the
provider is the folder. Keep blueprints small and composable (a zone, a record, a site), our own
thin compositions of the official providers; use a published module inside one only where it
carries real weight.

### The contract: blueprint.yml

```yaml
description: "A static site: a directory of built files served at a hostname over HTTPS"
categories: [web]                    # each on blueprints/categories.yml
inputs:
  hostname:
    description: "The site's hostname"
    required: true                   # every implementation accepts it, every deployment gives it
  assets:
    description: "The built files, relative to the deployment's file"
    required: true
    path: true                       # pim makes a relative value absolute (the deployment's dir)
  ttl:
    description: "Seconds"           # optional: every implementation has it, with a default
  token:
    description: "An API key"
    sensitive: true                  # the deployment gives a vault reference; never in a file
outputs:
  url: {description: "https://<hostname>"}
  origin: {description: "What the hostname's CNAME points at"}
```

No other keys but `data:` (below). Providers, variables and outputs are **read from the HCL**,
never written twice: do not list them in blueprint.yml beyond the contract.

### What holds data: `data:`, and disposable

A resource that holds data (a database, a bucket, a volume) is named under `data:`, per
implementation, by its address in that implementation's HCL. `pim deployment destroy` keeps it
(left out of the destroy plan, the deployment's state kept with it in it, status `kept`), lists it
in the plan and again after the run (it may go on costing money), and takes it only with
`--include-data`. A resource that holds data nobody needs back (a cache, a scratch bucket, a test
database) is marked `disposable: true`: it goes with the rest. A resource not named is not data:
it goes.

```yaml
data:
  digitalocean:
    digitalocean_database_cluster.this:
      description: "The app's database"           # kept by destroy
    digitalocean_spaces_bucket.cache:
      description: "Rendered pages, made again on demand"
      disposable: true                            # holds data, but goes with the rest
```

`pim validate` checks that each implementation is one of the blueprint's, each address a resource
of it, and only `description` and `disposable` under one.

`data:` names resources, never what is inside one: a server's own disk goes with the server. Put
the data on a resource of its own (a volume: `aws_ebs_volume`, `digitalocean_volume`, attached by
another resource) and name that, so the server can be replaced and destroyed; name the server
itself only when its own disk is the data.

Around what is kept, OpenTofu decides (`-exclude`): **what it depends on is kept** with it (its
network, its subnet), and pim lists those as `kept: what holds data depends on it`; **what depends
on it, or stands beside it, goes** (its address, its firewall rules, the volume's attachment). What
must outlive it is named under `data:` too, or made something it depends on (`depends_on`).

A plan keeps it as destroy does: `pim deployment apply -n` refuses a plan that would replace or
destroy a resource under `data:` (not disposable), and saves no plan. Change what forces it (below),
mark it disposable, or take the deployment down with `--include-data` first.

### What must not be replaced

A change OpenTofu can only make by destroying a resource and making it again replaces it, and for
one that holds data the plan is refused. Write implementations so that ordinary changes never do:

- A lookup that moves on its own (`data "aws_ami"` with `most_recent = true`) replaces the server
  on the next image: take the image as an input, or `lifecycle { ignore_changes = [ami] }`.
- An argument the provider cannot change in place (a name, a zone, a size on some providers) is an
  input a deployment sets once; where it may drift, `ignore_changes` it.

Input tiers: **required** (in every implementation, no default needed), **optional** (in every
implementation, with a default: portable), and an implementation's **extras** (its own variables,
not in the contract; a deployment that sets one is tied to that provider). Give every extra a
default where you can; one without a default is a warning (a target's `inputs:` may give it:
Cloudflare's `account_id`). Outputs the contract lists are guaranteed; an implementation may give
more.

### An implementation

Ordinary OpenTofu in `<blueprint>/<provider>/`, the folder named for the provider's local name in
`required_providers`:

```hcl
terraform {
  required_providers {
    cloudflare = { source = "cloudflare/cloudflare", version = "~> 5.0" }
  }
}
variable "hostname" { type = string }
variable "ttl" {
  type    = number
  default = 1                        # optional in the contract: a default
}
# ...resources...
output "url" { value = "https://${var.hostname}" }
```

- **No `provider` block, no backend, no credentials**: pim's generated root module configures the
  provider from the target (its `config:`), and the target's credentials reach tofu as its
  environment (`CLOUDFLARE_API_TOKEN`).
- A sensitive contract input is `sensitive = true` here too.
- An implementation spanning two providers is named for both (`digitalocean-cloudflare-dns/`) and
  chosen by a deployment's `implementation:`.

### Validate it

```
pim validate <org>/<name>   # every implementation against the contract
pim validate ./blueprints/x # one in a checkout, by its directory
pim validate                # every blueprint
```

It reads each folder with `tofu show -json -module=<dir>` (no init, no network) and fails on: an
input with no variable, an optional input whose variable has no default, a sensitive input not
sensitive, a missing output, no `required_providers`, HCL that does not parse, a category not on
the list (with "did you mean"), a contract with no implementation or no outputs, a key pim does
not read. Each finding is a row, THING RULE STATUS DETAIL (the blueprint for its contract,
`<blueprint>/<impl>` for an implementation; `--json` adds the file and field); exit 1 on a
fail, `--strict` on a warn too. Fix every `fail`; read every `warn`. Then `tofu init -backend=false && tofu validate`
in a copy of each implementation folder proves the provider's schema accepts it (anfs's own pim
suite does this for every blueprint it ships; another source has no runner from pim yet, so it
carries its own: a bats file copied from that test).

`tofu` is not on PATH: pim runs its pin through mise, and so do you, the same version (pim's
`PIM_PIN_TOFU`, in `lib/anfs/tools/pim/tofu.sh`):

```
mise x opentofu@1.13.9 -- tofu init -backend=false
mise x opentofu@1.13.9 -- tofu test
```

An implementation's contract suite is `tofu test` in its `tests/` folder (`<impl>/tests/*.tftest.hcl`;
anfs-sq1fu): `mock_provider "<provider>" {}`, so nothing reaches the provider's service and no
credential is read, with `run` blocks asserting the contract's outputs from its inputs and
`expect_failures` for what a variable's `validation` refuses (`tailnet/tailscale/tests/`). It needs
the provider's schema, so `tofu init` first; the bats suite runs it after `tofu validate`.

It is OpenTofu's `tofu test`, not Terraform's: a `run` block has no `state_key`. A mock provider
gives every computed value a made-up one, so a lookup the implementation reads (an image, a zone)
is given its values: `mock_data` and `mock_resource` in the `mock_provider`, or `override_data` and
`override_resource` (in the file, or in one `run`):

```hcl
mock_provider "aws" {
  mock_data "aws_ami" {
    defaults = { id = "ami-0123456789abcdef0" }
  }
}

override_data {
  target = data.aws_vpc.default
  values = { id = "vpc-0123" }
}

run "server" {
  command = plan
  variables { name = "web" }
  assert {
    condition     = aws_instance.this.ami == "ami-0123456789abcdef0"
    error_message = "the image the lookup found"
  }
}
```

## Targets

A target is a place (an account) and how to reach it: `targets/<name>/target.yml` in an
organisation's source, `<org>/<name>` like a blueprint. Its keys are `description`, `provider`,
`account`, `config`, `inputs`, `credentials` and `state`; any other, or no `provider`, is refused
wherever the target is read.

| Key | Is |
| --- | --- |
| `provider` | required: the provider's local name, which picks each blueprint's implementation folder |
| `account` | the account's id, for a person |
| `config` | the provider block's arguments; never a secret |
| `inputs` | values for every deployment on it whose implementation has the variable (Cloudflare's `account_id`) |
| `credentials` | `<ENV_NAME>: <reference>`: the provider's environment, each a secrets manager's reference (`op://...`), safe in git |
| `state` | none: local, in each deployment's run folder; else `backend: s3` (R2 too: the only remote one), its `config` (no `key`: pim's, one per deployment; no keys or profile: they are its credentials) and `credentials` (`AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` too: references; none, and the backend reads the provider's environment) |

```yaml
# targets/cloudflare/target.yml (an organisation's source)
description: "lgat's Cloudflare account"
provider: cloudflare
account: "<account id>"
inputs: {account_id: "<account id>"}
credentials:
  CLOUDFLARE_API_TOKEN: "op://lgat/cloudflare/token"
state:
  backend: s3
  config: {bucket: lgat-tofu-state, region: auto, endpoints: {s3: "https://<account id>.r2.cloudflarestorage.com"}, use_path_style: true}
  credentials:
    AWS_ACCESS_KEY_ID: "op://lgat/cloudflare/r2_access_key_id"
    AWS_SECRET_ACCESS_KEY: "op://lgat/cloudflare/r2_secret_access_key"
```

An AWS target: the region in `config:`, the two keys under `credentials:`. Its state may be kept
under other keys, another account's or R2's, by the same names under `state:`: pim keeps them
apart. The provider reads its keys from the environment; the backend reads the state's through a
profile pim writes in the run folder (`aws-state.config`: a `credential_process`, never a value),
which prints them from names of their own (`PIM_STATE_AWS_ACCESS_KEY_ID`).

```yaml
# targets/aws/target.yml
description: "lgat's AWS account"
provider: aws
account: "<account id>"
config: {region: ap-southeast-1}
credentials:
  AWS_ACCESS_KEY_ID: "op://lgat/aws/access_key_id"
  AWS_SECRET_ACCESS_KEY: "op://lgat/aws/secret_access_key"
state:
  backend: s3
  config: {bucket: lgat-tofu-state, region: auto, endpoints: {s3: "https://<account id>.r2.cloudflarestorage.com"}, use_path_style: true, skip_credentials_validation: true, skip_region_validation: true, skip_requesting_account_id: true, skip_s3_checksum: true}
  credentials:
    AWS_ACCESS_KEY_ID: "op://lgat/r2/access_key_id"
    AWS_SECRET_ACCESS_KEY: "op://lgat/r2/secret_access_key"
```

`pim target list` (provider and account), `pim target show <target>` (its inputs and its
credentials by name, never a value), `pim target path|cd <target>`. `pim target validate` has no
rules yet (a skip row).

## Deployments

A deployment is a blueprint applied to a target with values: `deployments/<name>.yml` in a
repository of the space that owns it (found through `wsm repo list`), addressed `<org>/<space
path>/<name>` (`anfs/technical/anfs-io`), or a bare name one deployment has. Its keys are
`description`, `blueprint`, `target`, `inputs`, `imports` and `implementation` (only where the
target's provider cannot choose: one spanning two providers).

```yaml
# deployments/www.yml (a space's repository)
blueprint: anfs/dns-record
target: lgat/cloudflare
inputs:
  zone_id: "<zone id>"
  name: www
  type: CNAME
  content: site.origin               # the deployment site's output origin
```

The tfvars are the target's `inputs:` (those the implementation has), then the deployment's; an
input that is no variable of the implementation is refused, and so is one it needs with no value.
A sensitive input is a reference, resolved for the tofu process alone (`TF_VAR_<name>`), never
written to a file.

What exists already (a zone made in a dashboard, today's tailnet policy) is adopted, never
created: the deployment's `imports:` names each resource of the implementation and its provider id
(`imports: {cloudflare_zone.this: <zone id>}`; write the ids an implementation's resources take
in a comment above each). The first plan says `1 to import, 0 to add`; a plan that would replace
what it imports is refused.

A value that is exactly `<deployment>.<output>` (a deployment of the same space, or
`<space>/<name>.<output>`) is a reference: pim plans the dependency first and passes its applied
output. Until it is applied the referring deployment is `waiting`. Two providers in one site are
two deployments wired this way.

`pim deployment list` (STATUS `validated`, `waiting`, `planned`, `applied`, `failed`; empty:
never planned), `pim deployment show <deployment>` (its blueprint, target, inputs, imports, state
folder and last plan).

## Plan, then apply: apply is the person's

`pim deployment apply -n <deployment>...` is the plan, dependencies first. In the deployment's run
folder (`~/.local/state/anfs/tools/pim/<org>/<space path>/<name>/`) it writes the root module
(`main.tf`) and `terraform.tfvars.json`, runs `tofu init` and `tofu validate` and, once the
target's credentials resolve, `tofu plan -out`. Nothing is applied. Each deployment ends:

| Status | Means |
| --- | --- |
| `validated` | written and validated; the credentials did not resolve (no fnox, a reference no manager takes), so no plan: exit 1, saying why |
| `waiting` | a reference's deployment has no outputs yet: it is applied first |
| `planned` | a saved plan; its row says `N to import, N to add, N to change, N to destroy` |
| `failed` | init, validate or plan failed (its log in `logs/`), or the plan would replace an import or what holds data |

An agent may plan: it is how a blueprint, a target or a deployment is proved. Resolving the
credentials is the person's (fnox, one Touch ID for the run), so a plan an agent runs alone
usually stops at `validated`: everything proved but the provider's answer. Say which it reached.

`pim deployment apply <deployment>...` applies the saved plans as they are: it shows them (THING
CHANGE STATUS DETAIL), then asks, and refuses with no saved plan or when the blueprint or a
reference's outputs moved since. **Apply changes real infrastructure: it is the person's, never an
agent's**, with or without `-y`. An agent plans, then hands back one ask of its own: the
deployments, what each plan does (imports, adds, changes, destroys), what is lost and the way
back. The person runs the apply.

Taking it down: `pim deployment destroy -n <deployment>` shows what goes (each resource, under its
deployment), what is kept (what holds data, and what that depends on: above), and its dependents (deployments whose inputs are its
outputs, with state), which go first, the last first. The run asks the person every time: at a
terminal they type its address; without one it is 77, unless `-y --confirm <its exact address>`
(an agent, only after the person's go; a bare `-y` is refused). pim's state is cleaned only after
tofu's destroy succeeds; a failure leaves it as it was and names the retry. The deployment's file
stays: `pim deployment apply -n` makes it again.
