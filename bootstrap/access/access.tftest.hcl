mock_provider "github" {}

variables {
  repository   = "owner/app"
  operator_key = "fixture-only-delivery-encryption-key"
  credential = {
    repository      = "owner/app"
    token           = "fixture"
    token_id        = "12345678-1234-4234-8234-123456789011"
    project_id      = "12345678-1234-4234-8234-123456789012"
    environment_id  = "12345678-1234-4234-8234-123456789013"
    manifest_sha256 = sha256(jsonencode({ services = { web = { build = {}, hostname = "web.example.org", port = 8080 } } }))
    services        = { web = { id = "12345678-1234-4234-8234-123456789014", domains = { "web.example.org" = "12345678-1234-4234-8234-123456789015" } } }
  }
}

run "one_scoped_entry" {
  command = plan
  assert {
    condition = (
      github_actions_secret.release.repository == "app" &&
      github_actions_secret.release.secret_name == "RAILWAY_RELEASE" &&
      github_actions_secret.release.value == jsonencode(var.credential)
    )
    error_message = "Deliver the complete binding only to the indicated repository."
  }
}

run "different_owner" {
  command = plan
  variables { repository = "other/app" }
  expect_failures = [var.credential]
}

run "missing_token" {
  command = plan
  variables {
    credential = {
      repository      = "owner/app"
      token           = ""
      token_id        = "12345678-1234-4234-8234-123456789011"
      project_id      = "12345678-1234-4234-8234-123456789012"
      environment_id  = "12345678-1234-4234-8234-123456789013"
      manifest_sha256 = sha256(jsonencode({ services = { web = { build = {}, hostname = "web.example.org", port = 8080 } } }))
      services        = { web = { id = "12345678-1234-4234-8234-123456789014", domains = { "web.example.org" = "12345678-1234-4234-8234-123456789015" } } }
    }
  }
  expect_failures = [var.credential]
}
