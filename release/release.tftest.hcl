mock_provider "graphql" {
  mock_data "graphql_query" {
    defaults = {
      query_response = <<-JSON
        {
          "data": {
            "projectToken": {
              "id": "12345678-1234-4234-8234-123456789011",
              "projectId": "12345678-1234-4234-8234-123456789012",
              "environmentId": "12345678-1234-4234-8234-123456789013"
            },
            "serviceInstance": {
              "serviceId": "12345678-1234-4234-8234-123456789014",
              "environmentId": "12345678-1234-4234-8234-123456789013",
              "serviceName": "web",
              "domains": {
                "customDomains": [
                  {
                    "id": "12345678-1234-4234-8234-123456789015",
                    "domain": "web.example.org",
                    "projectId": "12345678-1234-4234-8234-123456789012",
                    "environmentId": "12345678-1234-4234-8234-123456789013",
                    "serviceId": "12345678-1234-4234-8234-123456789014",
                    "targetPort": 8080,
                    "status": {
                      "verified": true
                    }
                  }
                ]
              }
            }
          }
        }
      JSON
    }
  }
}

variables {
  repository       = "owner/app"
  image_owner      = "example"
  image_tag        = "0123456789abcdef0123456789abcdef01234567"
  state_passphrase = "testing-only-encrypted-release-state"
  manifest         = { services = { web = { build = {}, hostname = "web.example.org", port = 8080 } } }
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

run "approved_release" {
  command = plan
  assert {
    condition = (
      output.services.web.image == "docker.io/example/app-web:0123456789abcdef0123456789abcdef01234567" &&
      graphql_mutation.image["web"].mutation_variables.serviceId == "12345678-1234-4234-8234-123456789014" &&
      graphql_mutation.image["web"].mutation_variables.environmentId == "12345678-1234-4234-8234-123456789013"
    )
    error_message = "Only the approved image, service and environment may be used."
  }
}

run "changed_manifest" {
  command = plan
  variables {
    manifest = { services = { web = { build = {}, hostname = "web.example.org", port = 8080, health_path = "/changed" } } }
  }
  expect_failures = [var.manifest]
}

run "different_repository" {
  command = plan
  variables { repository = "other/app" }
  expect_failures = [var.credential]
}

run "wrong_token_id" {
  command = plan
  variables {
    credential = {
      repository      = "owner/app"
      token           = "fixture"
      token_id        = "12345678-1234-4234-8234-123456789016"
      project_id      = "12345678-1234-4234-8234-123456789012"
      environment_id  = "12345678-1234-4234-8234-123456789013"
      manifest_sha256 = sha256(jsonencode({ services = { web = { build = {}, hostname = "web.example.org", port = 8080 } } }))
      services        = { web = { id = "12345678-1234-4234-8234-123456789014", domains = { "web.example.org" = "12345678-1234-4234-8234-123456789015" } } }
    }
  }
  expect_failures = [output.services]
}

run "wrong_domain_id" {
  command = plan
  variables {
    credential = {
      repository      = "owner/app"
      token           = "fixture"
      token_id        = "12345678-1234-4234-8234-123456789011"
      project_id      = "12345678-1234-4234-8234-123456789012"
      environment_id  = "12345678-1234-4234-8234-123456789013"
      manifest_sha256 = sha256(jsonencode({ services = { web = { build = {}, hostname = "web.example.org", port = 8080 } } }))
      services        = { web = { id = "12345678-1234-4234-8234-123456789014", domains = { "web.example.org" = "12345678-1234-4234-8234-123456789016" } } }
    }
  }
  expect_failures = [output.services]
}

run "wrong_service_id" {
  command = plan
  variables {
    credential = {
      repository      = "owner/app"
      token           = "fixture"
      token_id        = "12345678-1234-4234-8234-123456789011"
      project_id      = "12345678-1234-4234-8234-123456789012"
      environment_id  = "12345678-1234-4234-8234-123456789013"
      manifest_sha256 = sha256(jsonencode({ services = { web = { build = {}, hostname = "web.example.org", port = 8080 } } }))
      services        = { web = { id = "12345678-1234-4234-8234-123456789016", domains = { "web.example.org" = "12345678-1234-4234-8234-123456789015" } } }
    }
  }
  expect_failures = [output.services]
}
