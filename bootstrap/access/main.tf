# Operator only. Deployment jobs have no access to this local state.
terraform {
  required_version = "~> 1.13.0"
  required_providers {
    github = { source = "integrations/github", version = "= 6.13.0" }
  }
  backend "local" {}
  encryption {
    key_provider "pbkdf2" "operator" { passphrase = var.operator_key }
    method "aes_gcm" "operator" { keys = key_provider.pbkdf2.operator }
    state {
      method   = method.aes_gcm.operator
      enforced = true
    }
    plan {
      method   = method.aes_gcm.operator
      enforced = true
    }
  }
}

variable "operator_key" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.operator_key)) >= 32
    error_message = "Provide an independent operator passphrase."
  }
}

variable "repository" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[A-Za-z0-9-]+/[a-z0-9][a-z0-9._-]*$", var.repository))
    error_message = "Use the full owner and lowercase repository name."
  }
}

variable "credential" {
  type = object({
    repository      = string
    token           = string
    token_id        = string
    project_id      = string
    environment_id  = string
    manifest_sha256 = string
    services = map(object({
      id      = string
      domains = map(string)
    }))
  })
  sensitive = true
  nullable  = false
  validation {
    condition = (
      var.credential.repository == var.repository &&
      length(trimspace(var.credential.token)) > 0 &&
      can(regex("^[a-f0-9]{64}$", var.credential.manifest_sha256)) &&
      length(var.credential.services) > 0 &&
      length(distinct([for s in var.credential.services : s.id])) == length(var.credential.services) &&
      alltrue([for id in concat(
        [var.credential.token_id, var.credential.project_id, var.credential.environment_id],
        flatten([for service in var.credential.services : concat([service.id], values(service.domains))])
      ) : can(regex("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", id))])
    )
    error_message = "Provide the verified token and unique resource identities for this repository."
  }
}

provider "github" { owner = split("/", var.repository)[0] }

resource "github_actions_secret" "release" {
  repository  = split("/", var.repository)[1]
  secret_name = "RAILWAY_RELEASE"
  value       = jsonencode(var.credential)
  lifecycle { prevent_destroy = true }
}
