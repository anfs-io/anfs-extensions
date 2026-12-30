# tailnet on Tailscale (its official provider). The provider is configured by pim's root module,
# from the target: the tailnet from its config:, the credential from its environment
# (TAILSCALE_OAUTH_CLIENT_ID and TAILSCALE_OAUTH_CLIENT_SECRET, or TAILSCALE_API_KEY).
terraform {
  required_providers {
    tailscale = {
      source  = "tailscale/tailscale"
      version = "~> 0.30"
    }
  }
}

variable "policy" {
  type        = string
  description = "The tailnet policy file: HuJSON or JSON text"
}

variable "magic_dns" {
  type        = bool
  description = "MagicDNS on or off"
  default     = true
}

variable "nameservers" {
  type        = list(string)
  description = "The global nameservers, IPv4 or IPv6 addresses; none: the tailnet's left as they are"
  default     = []
}

variable "device_tags" {
  type        = map(set(string))
  description = "Each device's tags, by device id (its node id)"
  default     = {}

  validation {
    condition     = alltrue([for tags in values(var.device_tags) : length(tags) > 0 && alltrue([for t in tags : startswith(t, "tag:")])])
    error_message = "Each device's tags are a non-empty list of tag:<name>."
  }
}

variable "authorized_devices" {
  type        = set(string)
  description = "The devices approved on a tailnet that asks for approval, by device id (its node id)"
  default     = []

  validation {
    condition     = alltrue([for id in var.authorized_devices : length(id) > 0])
    error_message = "A device to authorize is its id: not empty."
  }
}

variable "overwrite_existing_policy" {
  type        = bool
  description = "Tailscale's own: replace a policy that is not the tailnet's default without importing it first (once)"
  default     = false
}

variable "reset_policy_on_destroy" {
  type        = bool
  description = "Tailscale's own: put the default policy back when the deployment is destroyed"
  default     = false
}

# Today's tailnet, adopted rather than overwritten (a deployment's imports:; the id is Tailscale's
# provider's word, any for the tailnet-wide ones):
#   imports:
#     tailscale_acl.this: acl
#     tailscale_dns_preferences.this: dns_preferences
#     tailscale_dns_nameservers.this[0]: dns_nameservers          # when it gives nameservers
#     'tailscale_device_tags.this["<node id>"]': <node id>       # each device it tags
resource "tailscale_acl" "this" {
  acl                        = var.policy
  overwrite_existing_content = var.overwrite_existing_policy
  reset_acl_on_destroy       = var.reset_policy_on_destroy
}

# Tailscale's resource takes one nameserver at least: none is the tailnet's left as they are
resource "tailscale_dns_nameservers" "this" {
  count       = length(var.nameservers) > 0 ? 1 : 0
  nameservers = var.nameservers
}

# MagicDNS after the nameservers: a tailnet's DNS is set in that order
resource "tailscale_dns_preferences" "this" {
  magic_dns  = var.magic_dns
  depends_on = [tailscale_dns_nameservers.this]
}

# Tags are the policy's (tagOwners): a device is tagged once the policy names its tags
resource "tailscale_device_tags" "this" {
  for_each   = var.device_tags
  device_id  = each.key
  tags       = each.value
  depends_on = [tailscale_acl.this]
}

# A device is approved after the policy (its tags' owners): where the tailnet asks for approval, the
# fleet's nodes and devices are the list, reviewed in the plan (anfs-zob9x Q6 a). Destroying it
# takes the approval back, never the device: deleting one is the host's tailnet adapter's
resource "tailscale_device_authorization" "this" {
  for_each   = var.authorized_devices
  device_id  = each.key
  authorized = true
  depends_on = [tailscale_acl.this]
}

output "magic_dns" {
  value = tailscale_dns_preferences.this.magic_dns
}

output "nameservers" {
  value = length(tailscale_dns_nameservers.this) > 0 ? tailscale_dns_nameservers.this[0].nameservers : tolist([])
}

output "device_tags" {
  value = tomap({ for id, d in tailscale_device_tags.this : id => sort(tolist(d.tags)) })
}

output "authorized_devices" {
  value = sort([for id, d in tailscale_device_authorization.this : d.device_id if d.authorized])
}
