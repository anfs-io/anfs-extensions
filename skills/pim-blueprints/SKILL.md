---
name: pim-blueprints
description: "Create or edit pim blueprints — a blueprint's contract (blueprints/<name>/blueprint.yml: description, categories, inputs, outputs) and its implementations (one OpenTofu folder per provider beside it), the source's blueprints/categories.yml, and the targets and deployments that use them. Use when the user wants infrastructure made outside this machine by OpenTofu as a reusable recipe (a DNS zone or record, a static site, later VMs and clouds), a new provider for an existing blueprint, a deployment's inputs wired to another's outputs, or to make `pim validate` pass."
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
  categories.yml           # the source's categories: name -> what it holds
  static-site/
    blueprint.yml          # the contract
    cloudflare/main.tf     # an implementation: ordinary OpenTofu, one folder per provider
    digitalocean/main.tf
```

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
in a copy of each implementation folder proves the provider's schema accepts it (the source's
bats suite does this for every shipped one).

An implementation's contract suite is `tofu test` in its `tests/` folder (`<impl>/tests/*.tftest.hcl`;
anfs-sq1fu): `mock_provider "<provider>" {}`, so nothing reaches the provider's service and no
credential is read, with `run` blocks asserting the contract's outputs from its inputs and
`expect_failures` for what a variable's `validation` refuses (`tailnet/tailscale/tests/`). It needs
the provider's schema, so `tofu init` first; the bats suite runs it after `tofu validate`.

## Targets and deployments

```yaml
# targets/cloudflare/target.yml (an organisation's source)
description: "lgat's Cloudflare account"
provider: cloudflare                 # picks the implementation folder
account: "<account id>"              # for a person
config: {}                           # provider block arguments, never a secret
inputs: {account_id: "<account id>"} # for every deployment whose implementation has the variable
credentials:
  CLOUDFLARE_API_TOKEN: "op://lgat/cloudflare/token"   # a reference, safe in git
state:                               # none: each deployment's state is local, in its run folder
  backend: s3                        # OpenTofu's s3 backend (R2 too); key is pim's, one per deployment
  config: {bucket: lgat-tofu-state, region: auto, endpoints: {s3: "https://<account id>.r2.cloudflarestorage.com"}, use_path_style: true}
  credentials:                       # the backend's environment, references as the provider's
    AWS_ACCESS_KEY_ID: "op://lgat/cloudflare/r2_access_key_id"
    AWS_SECRET_ACCESS_KEY: "op://lgat/cloudflare/r2_secret_access_key"
```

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

What exists already (a zone made in a dashboard, today's tailnet policy) is adopted, never
created: the deployment's `imports:` names each resource of the implementation and its provider id
(`imports: {cloudflare_zone.this: <zone id>}`; write the ids an implementation's resources take
in a comment above each). The first plan says `1 to import, 0 to add`; a plan that would replace
what it imports is refused.

A value that is exactly `<deployment>.<output>` (a deployment of the same space, or
`<space>/<name>.<output>`) is a reference: pim plans the dependency first and passes its applied
output. Until it is applied the referring deployment is `waiting` (its root module written and
validated, nothing planned). Two providers in one site are two deployments wired this way.

Then: `pim deployment apply -n <deployment>...`, the plan (root module and
`terraform.tfvars.json` in `~/.local/state/anfs/tools/pim/<org>/<space path>/<name>/`, init,
validate, `plan -out` once the target's credentials resolve; nothing applied), and `pim
deployment apply <deployment>...` (the saved plan, as it is).

Taking it down: `pim deployment destroy -n <deployment>` shows what goes (each resource, under its
deployment), what is kept (data, above), and its dependents (deployments whose inputs are its
outputs, with state), which go first, the last first. The run asks the person every time: at a
terminal they type its address; without one it is 77, unless `-y --confirm <its exact address>`
(an agent, only after the person's go; a bare `-y` is refused). pim's state is cleaned only after
tofu's destroy succeeds; a failure leaves it as it was and names the retry. The deployment's file
stays: `pim deployment apply -n` makes it again.
