# Operator only. The bucket cannot hold the state that creates it.
terraform {
  required_version = "~> 1.13.0"
  required_providers {
    github     = { source = "integrations/github", version = "= 6.13.0" }
    cloudflare = { source = "cloudflare/cloudflare", version = "= 5.26.0" }
  }
  backend "local" {}
  encryption {
    key_provider "pbkdf2" "bootstrap" { passphrase = var.bootstrap_passphrase }
    method "aes_gcm" "bootstrap" { keys = key_provider.pbkdf2.bootstrap }
    state {
      method   = method.aes_gcm.bootstrap
      enforced = true
    }
    plan {
      method   = method.aes_gcm.bootstrap
      enforced = true
    }
  }
}

# The operator's CLOUDFLARE_API_TOKEN stays out of input variables and outputs.
provider "cloudflare" {}

variable "bootstrap_passphrase" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(var.bootstrap_passphrase) >= 32
    error_message = "Use an independent bootstrap key of at least 32 characters."
  }
}

variable "state_passphrase" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = can(regex("^[0-9a-f]{96}$", var.state_passphrase))
    error_message = "Supply 48 random bytes encoded as lowercase hex for the application state."
  }
}

variable "repository" {
  type = string
  validation {
    condition     = can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$", var.repository))
    error_message = "Use the destination owner/repository."
  }
}

variable "cloudflare_account_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_account_id))
    error_message = "Supply the 32-character Cloudflare account ID."
  }
}

variable "state_bucket" {
  type = string
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.state_bucket))
    error_message = "Use a unique R2 bucket name of 3–63 lowercase letters, digits and interior hyphens."
  }
}

# Bind these inputs to one encrypted state. Changing the key would make
# release.tfstate unreadable, even if the bucket and token were unchanged.
resource "terraform_data" "deployment" {
  input = var.state_passphrase
  triggers_replace = {
    repository = var.repository
    account    = var.cloudflare_account_id
    bucket     = var.state_bucket
    key_hash   = sha256(var.state_passphrase)
  }
  lifecycle {
    prevent_destroy = true
    precondition {
      condition     = var.bootstrap_passphrase != var.state_passphrase
      error_message = "Bootstrap and application state must have independent keys."
    }
  }
}

resource "cloudflare_r2_bucket" "state" {
  account_id   = var.cloudflare_account_id
  name         = var.state_bucket
  jurisdiction = "default"
  lifecycle { prevent_destroy = true }
}

data "cloudflare_account_api_token_permission_groups_list" "r2" {
  account_id = var.cloudflare_account_id
  name       = "Workers R2 Storage Bucket Item Write"
  lifecycle {
    postcondition {
      condition     = length(self.result) == 1 && alltrue([for group in self.result : group.name == self.name])
      error_message = "Expected exactly one matching R2 object permission group."
    }
  }
}

resource "cloudflare_account_token" "state" {
  account_id = var.cloudflare_account_id
  name       = "${var.state_bucket}-backend"
  policies = [{
    effect            = "allow"
    permission_groups = [{ id = one(data.cloudflare_account_api_token_permission_groups_list.r2.result).id }]
    resources         = jsonencode({ "com.cloudflare.edge.r2.bucket.${var.cloudflare_account_id}_default_${cloudflare_r2_bucket.state.name}" = "*" })
  }]
  lifecycle {
    prevent_destroy = true
    postcondition {
      condition     = can(regex("^[0-9a-f]{32}$", self.id)) && try(length(self.value) > 0, false)
      error_message = "Restore the encrypted bootstrap backup if the original token value is missing."
    }
  }
}

output "repository" { value = var.repository }

# Provider credentials stay on the operator machine. Only the five backend
# settings are written to the destination repository.
provider "github" { owner = split("/", var.repository)[0] }

locals {
  backend_inputs = {
    CLOUDFLARE_ACCOUNT_ID   = var.cloudflare_account_id
    STATE_BUCKET            = cloudflare_r2_bucket.state.name
    STATE_ACCESS_KEY_ID     = cloudflare_account_token.state.id
    STATE_SECRET_ACCESS_KEY = sha256(cloudflare_account_token.state.value)
    STATE_PASSPHRASE        = terraform_data.deployment.input
  }
}

resource "github_actions_secret" "backend" {
  for_each    = toset(keys(local.backend_inputs))
  repository  = split("/", var.repository)[1]
  secret_name = each.key
  value       = local.backend_inputs[each.key]
  lifecycle { prevent_destroy = true }
}
