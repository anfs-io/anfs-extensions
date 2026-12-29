# The contract's suite for tailnet's tailscale implementation (porthole, anfs-sq1fu): OpenTofu's
# mock provider, so nothing reaches Tailscale and no credential is read. The provider's schema is
# needed (tofu init: the provider in pim's plugin cache). In a copy of the folder:
#   tofu init -backend=false && tofu test

mock_provider "tailscale" {}

variables {
  policy = <<-EOT
    // the fleet's policy, HuJSON: comments kept
    {
      "tagOwners": {"tag:node": ["autogroup:admin"]},
      "grants": [{"src": ["autogroup:member"], "dst": ["tag:node"], "ip": ["*"]}],
    }
  EOT
}

run "defaults" {
  command = apply

  assert {
    condition     = tailscale_acl.this.acl == var.policy
    error_message = "The policy is given to Tailscale as the text it was given."
  }
  assert {
    condition     = tailscale_acl.this.overwrite_existing_content == false && tailscale_acl.this.reset_acl_on_destroy == false
    error_message = "A policy is neither overwritten unimported nor reset on destroy unless the deployment says so."
  }
  assert {
    condition     = output.magic_dns == true
    error_message = "MagicDNS is on by default."
  }
  assert {
    condition     = length(tailscale_dns_nameservers.this) == 0 && length(output.nameservers) == 0
    error_message = "No nameservers by default: the tailnet's left as they are (Tailscale's resource takes one at least)."
  }
  assert {
    condition     = length(tailscale_device_tags.this) == 0 && length(output.device_tags) == 0
    error_message = "No device is tagged by default."
  }
  assert {
    condition     = length(tailscale_device_authorization.this) == 0 && length(output.authorized_devices) == 0
    error_message = "No device is authorized by default."
  }
}

run "authorized_devices" {
  command = apply

  variables {
    authorized_devices = ["nDef456CNTRL", "nAbc123CNTRL"]
  }

  assert {
    condition     = tailscale_device_authorization.this["nAbc123CNTRL"].device_id == "nAbc123CNTRL" && tailscale_device_authorization.this["nAbc123CNTRL"].authorized
    error_message = "A device is authorized by its id."
  }
  assert {
    condition     = output.authorized_devices == tolist(["nAbc123CNTRL", "nDef456CNTRL"])
    error_message = "The devices authorized, sorted."
  }
}

run "an_empty_device_id_is_refused" {
  command = plan

  variables {
    authorized_devices = [""]
  }

  expect_failures = [var.authorized_devices]
}

run "dns_and_tags" {
  command = apply

  variables {
    magic_dns   = false
    nameservers = ["1.1.1.1", "2606:4700:4700::1111"]
    device_tags = {
      "nAbc123CNTRL" = ["tag:node", "tag:anfs"]
      "nDef456CNTRL" = ["tag:node"]
    }
  }

  assert {
    condition     = output.magic_dns == false
    error_message = "MagicDNS off when the deployment says so."
  }
  assert {
    condition     = output.nameservers == tolist(["1.1.1.1", "2606:4700:4700::1111"])
    error_message = "The nameservers, in order."
  }
  assert {
    condition     = tailscale_device_tags.this["nAbc123CNTRL"].device_id == "nAbc123CNTRL"
    error_message = "A device is tagged by its id."
  }
  assert {
    condition     = jsonencode(output.device_tags) == jsonencode({ "nAbc123CNTRL" = ["tag:anfs", "tag:node"], "nDef456CNTRL" = ["tag:node"] })
    error_message = "Each device's tags, as applied, sorted."
  }
}

run "a_tag_without_its_prefix_is_refused" {
  command = plan

  variables {
    device_tags = { "nAbc123CNTRL" = ["node"] }
  }

  expect_failures = [var.device_tags]
}

run "a_device_with_no_tags_is_refused" {
  command = plan

  variables {
    device_tags = { "nAbc123CNTRL" = [] }
  }

  expect_failures = [var.device_tags]
}
