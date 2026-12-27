# Application starter

Copy the tracked files into a lowercase application repository. Each project
owns its hosting manifest, provider locks, deployment workflow, state and
recovery material. The default branch is `main`. The template itself has no
`hosting.json`, so its deployment stops after the guard.

## Ownership

| Root | Run by | State and purpose |
| --- | --- | --- |
| `bootstrap/` | Operator | Encrypted local state for a dedicated R2 state bucket, a bucket-only token and five Actions secrets |
| `infra/` | Operator | Encrypted local state for the Railway project, services, variables, settings, domains, DNS and optional data resources |
| `bootstrap/railway/` | Operator | Separate encrypted state for one project token in one environment |
| `bootstrap/access/` | Operator | Separate encrypted state for the repository's `RAILWAY_RELEASE` secret |
| `release/` | Actions | Encrypted `release.tfstate` in the project bucket for one image deployment operation per service |

Keep the operator keys, provider credentials and runtime values out of
Actions. Keep a recoverable encrypted backup of every state independently of
its key. The operator and release roots deliberately have different keys,
even though both accept a variable called `state_passphrase`.

## First deployment

1. Copy `bootstrap/`, `infra/`, `release/`, `scripts/`, `.github/workflows/`,
   `hosting.schema.json`, `hosting.json.example` and the ignore rules from Git.
   Include all tracked provider locks. Keep the isolation check in both
   workflows. Validate your copy in a pull request.
2. Edit a copy of the example as `hosting.json`. Run the schema check below.
   Provide a public prebuilt image or a Dockerfile for each service. For built
   images, supply `DOCKER_USERNAME` and `DOCKER_PASSWORD` for the existing Docker
   Hub publisher and allow public pulls of `docker.io/<owner>/<repo>-<service>`.
3. Follow the [operator procedure](bootstrap/README.md). For a new repository
   that builds images, first land the workflow with only the manual trigger
   enabled. Dispatch **Deploy** on `main` with **publish_only** checked. Confirm
   the SHA tags are pullable. Use that revision for operator setup. Restore
   the normal push trigger after verifying access. Prebuilt services need no
   build or registry login and can be prepared before merging the manifest.
4. Confirm **Check** passes. A push to `main` or a normal manual dispatch on
   that branch validates the local manifest, builds images, checks live
   identities and applies an encrypted saved release plan serially. Verify
   the exact active images, public probes and recovery backup.

For an existing project, pause writers and review existing state and live IDs
first. Back up data and state. Transfer ownership with separately reviewed
state-only removal and import plans. Preserve the old backend and credentials
until verification. Starting with empty state against an existing service can
create duplicates or overwrite secrets.

## Manifest and runtime

Choose exactly one of `build` or `image` per service and set `port`. Built
images use the full revision tag. Pin prebuilt images to an immutable release.
Omit `hostname` for internal services. A public service can have aliases.
Set `health_path` to a path returning HTTP 2xx, defaulting to `/`.
Setting `health_check` to false disables only Railway's deployment probe.
The [schema](hosting.schema.json) also covers volumes and replicas.

Use `env` for public configuration. Declare names in `secrets` as a list or a
map from environment variable to operator secret name. Supply values via the
operator's `app_secrets` input. The example requires `SESSION_SECRET`.
Never put secret values in the manifest. Supply project-owned identity and
telemetry settings only when required. Setting `observability` to false opts
a service out of the optional operator telemetry configuration.

A manifest change needs operator review before a release. Reconcile the
project in `infra/`, review the new binding and update the existing delivery
state. Do this before merging the new manifest with competing releases paused.
The bound digest covers the complete manifest encoded by OpenTofu. Formatting
changes alone leave the digest unchanged.

## Release checks

The deployment receives `RAILWAY_RELEASE`, the five backend entries and the
Docker namespace for built images. The registry write token is used in the
build job. The project token uses Railway's `Project-Access-Token` header.
Each service must have the expected name, ID, environment and verified domain
set, including ports and aliases. Both [general](scripts/review-plan.jq) and
[release](scripts/review-release.jq) checks inspect the saved plan. Any
unexpected address, identity, image, drift, deferred read, unknown check,
move, import, deletion or replacement stops deployment. Never log or upload
JSON plans. They include secret values.

After a successful apply, the verifier checks each service's configured
image, latest successful deployment and active deployment ID. Public
health probes run separately. A successful build alone does not establish
production readiness. Use the [credential retirement procedure](bootstrap/retire/README.md)
only after verifying deployment, every remaining caller and recovery.

## Local checks

Use OpenTofu 1.13.0. Run `actionlint`, `bash scripts/check-isolation.sh`,
`tofu fmt -check -recursive` and
`check-jsonschema --schemafile hosting.schema.json hosting.json.example`
with `hosting.json` added if present. Follow [Check](.github/workflows/check.yml)
for the locked, backend-disabled initialization and mock tests. After
initialization run `python3 scripts/test-release.py` for real encrypted
plans against loopback fixtures and `python3 scripts/test-deployment.py`
for failed, stale and mismatched deployment responses. The checks need no
live credentials.
