# Application starter

This template declares one example web service in [hosting.json](hosting.json). The [editor schema](hosting.schema.json) forwards to the canonical schema. [Check](.github/workflows/check.yml) validates the contract on pull requests, main and manual runs. It has read-only access, receives no secrets and cannot publish or deploy.

## Set up a project

1. Copy the manifest, schema and Check workflow into the new repository. Supply the Dockerfile, web process and application tests. Replace the example hostname, port, health path, environment values and secret names with your requirements. Keep credentials and provider choices out of the manifest.
2. Follow the [central hosting guide](https://github.com/crvouga-organization/personal/tree/main/packages/infra/tofu/hosting) in `personal` to prepare isolated state, operator credentials, runtime inputs, compute and routing. The shared workflow supports a publish-only first build. Verify the image, DNS, HTTPS, recovery and first release before enabling automatic deployments.
3. Replace validation-only Check with the thin caller from the guide using your actual default branch. Keep pull requests free of credentials. The central workflow builds, reviews and applies the deployment, then checks the active revision and readiness.

Keep migrations, application-specific checks and rollback compatibility in your application. Manage infrastructure and provider changes in `personal`. Never copy another project’s state or credentials.
