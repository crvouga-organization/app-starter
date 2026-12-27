mock_provider "railway" {
  mock_resource "railway_project" {
    defaults = {
      id                  = "12345678-1234-4234-8234-123456789012"
      default_environment = { id = "12345678-1234-4234-8234-123456789013", name = "production" }
    }
  }
  mock_resource "railway_service" {
    defaults = { id = "12345678-1234-4234-8234-123456789014" }
  }
  mock_resource "railway_custom_domain" {
    defaults = {
      id                        = "12345678-1234-4234-8234-123456789015"
      dns_record_value          = "service.up.railway.app"
      verification_host_label   = "_railway-verify.app.example.com"
      verification_record_value = "verification-value"
    }
  }
}
mock_provider "graphql" {}
mock_provider "cloudflare" {
  mock_data "cloudflare_zone" {
    defaults = { id = "zone-other" }
  }
  mock_data "cloudflare_account_api_token_permission_groups_list" {
    defaults = { result = [{ id = "group-id", name = "Workers R2 Storage Bucket Item Write", scopes = [] }] }
  }
}
mock_provider "planetscale" {
  mock_resource "planetscale_postgres_branch_role" {
    defaults = {
      username        = "app.abc"
      password        = "pw"
      access_host_url = "host.example.com"
      database_name   = "appdb"
    }
  }
}

variables {
  state_passphrase             = "test-only-passphrase-of-at-least-32-characters"
  repository                   = "owner/app"
  image_tag                    = "revision"
  railway_token                = "railway-token"
  cloudflare_api_token         = "cloudflare-token"
  cloudflare_account_id        = "account"
  planetscale_service_token_id = "planetscale-id"
  planetscale_service_token    = "planetscale-token"
  project_name                 = "app"
  image_owner                  = "owner"
  image_prefix                 = "app"
  postgres_organization        = "org"
  database_name                = "appdb"
  bucket_name                  = "app-bucket"
  state_bucket                 = "app-state"
  zones                        = { "example.com" = "zone-primary" }
  primary_zone                 = "example.com"
  app_secrets                  = { SESSION_SECRET = "session" }
  manifest = {
    services = {
      web = {
        build       = { dockerfile = "./Dockerfile", context = "." }
        hostname    = "web.example.com"
        aliases     = [{ hostname = "www.example.app", zone = "example.app", proxied = true }]
        port        = 8080
        health_path = "/health"
        railway     = { sleep = false }
        env         = { PORT = 8080, MODE = "production" }
        secrets     = ["SESSION_SECRET"]
      }
      sidecar = {
        image = "ghcr.io/vendor/sidecar:1.0.0"
        port  = 4848
      }
    }
  }
}

run "hosts_the_manifest_with_own_resources" {
  command = plan
  assert {
    condition     = module.service["web"].id != null && length(module.service) == 1 && length(module.internal_service) == 1
    error_message = "Services with a hostname are public; the others are internal."
  }
  assert {
    condition = (
      output.release_binding.manifest_sha256 == sha256(jsonencode(var.manifest)) &&
      output.release_binding.repository == var.repository &&
      output.release_binding.project_id == railway_project.this.id &&
      output.release_binding.environment_id == railway_project.this.default_environment.id &&
      output.release_binding.services.web.id == module.service["web"].id &&
      output.release_binding.services.sidecar.id == module.internal_service["sidecar"].id &&
      length(output.release_binding.services.sidecar.domains) == 0 &&
      length(output.release_binding.services.web.domains) == 2 &&
      output.release_binding.services.web.domains["web.example.com"] == module.service["web"].domain_id &&
      output.release_binding.services.web.domains["www.example.app"] == railway_custom_domain.alias["www.example.app"].id
    )
    error_message = "Bind every service, its domains and the exact manifest to this environment."
  }
  assert {
    condition     = local.images["web"] == "docker.io/owner/app-web:revision" && local.images["sidecar"] == "ghcr.io/vendor/sidecar:1.0.0"
    error_message = "Built services use this repository's registry and run revision; others keep their image."
  }
  assert {
    condition     = nonsensitive(local.variables["web"]).DATABASE_URL == "postgres://app.abc:pw@host.example.com/appdb?sslmode=require"
    error_message = "DATABASE_URL comes from this repository's own PlanetScale branch."
  }
  assert {
    condition     = nonsensitive(local.variables["web"]).S3_BUCKET == "app-bucket" && nonsensitive(local.variables["web"]).SESSION_SECRET == "session"
    error_message = "Variables combine env, this repository's secrets and its own storage/database."
  }
  assert {
    condition     = !contains(keys(nonsensitive(local.variables["web"])), "OTEL_EXPORTER_OTLP_ENDPOINT")
    error_message = "No OTEL injection when otel is null."
  }
  assert {
    condition     = cloudflare_dns_record.alias["www.example.app"].zone_id == "zone-other" && cloudflare_dns_record.alias["www.example.app"].proxied
    error_message = "Aliases resolve existing application-owned zones."
  }
  assert {
    condition     = length(planetscale_postgres_branch.this) == 1 && length(cloudflare_r2_bucket.app) == 1
    error_message = "A database and bucket are created only when declared."
  }
}

run "rejects_ambiguous_services" {
  command = plan
  variables {
    manifest = { services = { web = { image = "x", build = { dockerfile = "Dockerfile" }, port = 80 } } }
  }
  expect_failures = [var.manifest]
}

run "rejects_unknown_fields" {
  command = plan
  variables {
    manifest = { services = { web = { image = "x", port = 80, platform = ["DATABASE_URL"] } } }
  }
  expect_failures = [var.manifest]
}

run "image_only_without_optional_inputs" {
  command = plan
  variables {
    manifest = { services = {
      worker = { image = "docker.io/example/worker:1", port = 8080 }
    } }
    app_secrets                  = {}
    zones                        = {}
    primary_zone                 = ""
    cloudflare_api_token         = ""
    image_owner                  = ""
    postgres_organization        = ""
    planetscale_service_token_id = ""
    planetscale_service_token    = ""
    database_name                = ""
    bucket_name                  = ""
  }
  assert {
    condition = (
      local.images["worker"] == "docker.io/example/worker:1" &&
      length(local.variables["worker"]) == 0 &&
      length(module.internal_service) == 1 && length(module.service) == 0 &&
      length(planetscale_postgres_branch.this) == 0 && length(cloudflare_r2_bucket.app) == 0 &&
      length(cloudflare_account_token.app) == 0
    )
    error_message = "An internal published image needs no build, public zone, app secrets, database or object storage."
  }
}

run "rejects_state_bucket_for_data" {
  command = plan
  variables { bucket_name = "app-state" }
  expect_failures = [var.bucket_name]
}

run "rejects_empty_secret" {
  command = plan
  variables { app_secrets = { SESSION_SECRET = "" } }
  expect_failures = [var.app_secrets]
}
