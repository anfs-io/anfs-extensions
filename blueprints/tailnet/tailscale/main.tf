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
  description = "The global nameservers, IPv4 or IPv6 addresses"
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

resource "tailscale_acl" "this" {
  acl                        = var.policy
  overwrite_existing_content = var.overwrite_existing_policy
  reset_acl_on_destroy       = var.reset_policy_on_destroy
}

resource "tailscale_dns_nameservers" "this" {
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

output "magic_dns" {
  value = tailscale_dns_preferences.this.magic_dns
}

output "nameservers" {
  value = tailscale_dns_nameservers.this.nameservers
}

output "device_tags" {
  value = { for id, d in tailscale_device_tags.this : id => sort(tolist(d.tags)) }
}
