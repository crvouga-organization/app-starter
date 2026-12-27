variable "state_passphrase" {
  type      = string
  sensitive = true
  validation {
    condition     = length(var.state_passphrase) >= 32
    error_message = "Use at least 32 characters."
  }
}

variable "repository" {
  type        = string
  description = "owner/name of this repository."
  validation {
    condition     = can(regex("^[A-Za-z0-9-]+/[a-z0-9][a-z0-9._-]*$", var.repository))
    error_message = "Use owner/name with a lowercase repository name."
  }
}

variable "image_tag" {
  type        = string
  description = "Revision of every image this run built from the repository."
}

variable "manifest" {
  type        = any
  description = "This repository's hosting.json (hosting.schema.json)."
  validation {
    condition = alltrue([for name, service in try(var.manifest.services, {}) :
      can(regex("^[a-z][a-z0-9-]{0,62}$", name)) &&
      (try(service.image, null) == null) != (try(service.build, null) == null) &&
      can(tonumber(service.port))
    ])
    error_message = "Each service needs a lowercase name, exactly one of build or image, and a port."
  }
  validation {
    condition     = length(try(var.manifest.services, {})) > 0
    error_message = "Declare at least one service."
  }
  validation {
    condition = (
      length(setsubtract(keys(var.manifest), keys(jsondecode(file("${path.module}/../hosting.schema.json")).properties))) == 0 &&
      alltrue([for service in values(try(var.manifest.services, {})) :
        length(setsubtract(keys(service), keys(jsondecode(file("${path.module}/../hosting.schema.json"))["$defs"].service.properties))) == 0
      ])
    )
    error_message = "hosting.json has a field hosting.schema.json does not define."
  }
}

# Runtime values come from the operator. The manifest maps secret names to variables.
variable "app_secrets" {
  type      = map(string)
  sensitive = true
  default   = {}
  validation {
    condition     = alltrue([for value in values(var.app_secrets) : try(length(trimspace(value)) > 0, false)])
    error_message = "Supply a nonempty value for each application secret."
  }
}

variable "railway_token" {
  type      = string
  sensitive = true
}
variable "cloudflare_api_token" {
  type      = string
  sensitive = true
}
variable "cloudflare_account_id" {
  type        = string
  description = "Cloudflare account id owning the DNS zones in var.zones."
}
variable "planetscale_service_token_id" {
  type      = string
  sensitive = true
}
variable "planetscale_service_token" {
  type      = string
  sensitive = true
}

variable "project_name" {
  type        = string
  description = "Railway project name for this repository."
}
variable "region" {
  type        = string
  default     = "us-west2"
  description = "Railway region."
}
variable "image_owner" {
  type        = string
  description = "Docker Hub namespace used in image names (the Docker Hub username)."
}
variable "image_prefix" {
  type        = string
  description = "The Docker Hub prefix is the repository name."
  validation {
    condition     = var.image_prefix == try(split("/", var.repository)[1], "")
    error_message = "Use the repository name as the common image prefix for setup and releases."
  }
}

variable "zones" {
  type        = map(string)
  description = "DNS zones this repository manages hostnames in: zone name => Cloudflare zone id."
  default     = {}
}
variable "primary_zone" {
  type        = string
  default     = ""
  description = "Zone (key of var.zones) for services' hostnames. Empty: no public hostnames."
}

variable "postgres_organization" {
  type        = string
  description = "PlanetScale organization for this repository's database."
}
variable "postgres_region" {
  type    = string
  default = "us-east"
}
variable "postgres_cluster_size" {
  type        = string
  default     = "PS_5_AWS_ARM"
  description = "PlanetScale Postgres branch cluster size (single-node, no replicas)."
}
variable "database_name" {
  type        = string
  default     = ""
  description = "PlanetScale database name. Empty: this repository uses no database."
}

variable "state_bucket" {
  type        = string
  description = "The project state bucket from bootstrap. Keep it separate from application storage."
  nullable    = false
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.state_bucket))
    error_message = "Provide the dedicated release state bucket name."
  }
}

variable "bucket_name" {
  type        = string
  default     = ""
  description = "R2 bucket name. Empty: this repository uses no object storage."
  validation {
    condition     = var.bucket_name != var.state_bucket
    error_message = "Choose a separate bucket for application data."
  }
}

variable "storage_env" {
  type        = map(string)
  default     = {}
  description = "Rename the injected S3_* values: environment variable => one of S3_BUCKET, S3_ENDPOINT, S3_REGION, S3_ACCESS_KEY_ID, S3_SECRET_ACCESS_KEY."
}

variable "otel" {
  type = object({
    endpoint            = string
    headers             = string
    resource_attributes = string
  })
  default     = null
  description = "Observability ingest for this repository (its own stack/credential). Null: no OTEL injection."
}
