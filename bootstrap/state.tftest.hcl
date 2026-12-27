mock_provider "github" {}
mock_provider "cloudflare" {
  mock_data "cloudflare_account_api_token_permission_groups_list" {
    defaults = { result = [{ id = "object-write", name = "Workers R2 Storage Bucket Item Write", scopes = [] }] }
  }
  mock_resource "cloudflare_account_token" {
    defaults = { id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", value = "mock-token" }
  }
}

variables {
  repository            = "owner/app"
  cloudflare_account_id = "1234567890abcdef1234567890abcdef"
  state_bucket          = "owner-app-tofu-state"
  bootstrap_passphrase  = "mock-bootstrap-key-for-offline-tests"
  state_passphrase      = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
}

run "isolated_backend" {
  command = plan
  assert {
    condition = (
      cloudflare_r2_bucket.state.account_id == var.cloudflare_account_id &&
      cloudflare_r2_bucket.state.jurisdiction == "default" &&
      cloudflare_account_token.state.account_id == var.cloudflare_account_id &&
      data.cloudflare_account_api_token_permission_groups_list.r2.account_id == var.cloudflare_account_id &&
      one(cloudflare_account_token.state.policies).effect == "allow" &&
      one(one(cloudflare_account_token.state.policies).permission_groups).id == "object-write" &&
      one(cloudflare_account_token.state.policies).resources == jsonencode({
        "com.cloudflare.edge.r2.bucket.1234567890abcdef1234567890abcdef_default_owner-app-tofu-state" = "*"
      })
    )
    error_message = "Allow only object access in this account's single state bucket."
  }
  assert {
    condition = output.repository == var.repository && length(github_actions_secret.backend) == 5 && alltrue([
      for name, value in {
        CLOUDFLARE_ACCOUNT_ID   = var.cloudflare_account_id
        STATE_BUCKET            = var.state_bucket
        STATE_ACCESS_KEY_ID     = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        STATE_SECRET_ACCESS_KEY = sha256("mock-token")
        STATE_PASSPHRASE        = var.state_passphrase
      } :
      github_actions_secret.backend[name].repository == "app" &&
      github_actions_secret.backend[name].secret_name == name &&
      github_actions_secret.backend[name].value == value &&
      issensitive(github_actions_secret.backend[name].value)
    ])
    error_message = "Hand off only the repository's backend inputs, never the raw token or bootstrap key."
  }
}

run "rejects_wildcard_bucket" {
  command = plan
  variables {
    state_bucket = "*"
  }
  expect_failures = [var.state_bucket]
}

run "rejects_missing_state_key" {
  command = plan
  variables {
    state_passphrase = ""
  }
  expect_failures = [var.state_passphrase]
}

run "rejects_reused_keys" {
  command = plan
  variables {
    bootstrap_passphrase = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  }
  expect_failures = [terraform_data.deployment]
}

run "rejects_account_wide_permissions" {
  command = plan
  override_data {
    target = data.cloudflare_account_api_token_permission_groups_list.r2
    values = { result = [{ id = "admin", name = "Workers R2 Storage Write", scopes = [] }] }
  }
  expect_failures = [data.cloudflare_account_api_token_permission_groups_list.r2]
}
