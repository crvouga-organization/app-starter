# app-starter

Copy this starter into an application repository. Its workflows validate a
local manifest, publish built images to Docker Hub, deploy with OpenTofu and
probe each public service. The repository owns its Railway project, DNS
records, optional storage and database branch, and encrypted deployment state.

## Adopt the starter

1. Use the template or copy the tracked files in `bootstrap/`, `infra/` and
   `scripts/` (including both provider locks), `hosting.schema.json`,
   `hosting.json.example` and both workflows under `.github/workflows/`.
   Merge the ignore rules in `.gitignore`. Copy from Git, never from an
   initialized work directory. Keep the **Check** job and isolation guard
   when merging with existing workflows. The workflows assume `main`.
2. Prepare a public image or add your app and Dockerfile. Copy
   `hosting.json.example` to `hosting.json` and edit it. Use
   `"$schema": "./hosting.schema.json"` and keep both files at the root.
   With no `hosting.json` the deploy workflow skips deployment.
3. Follow the [operator bootstrap](bootstrap/README.md) **before** pushing
   the manifest to `main`. Set the additional repository secrets and
   variables below. Use credentials dedicated to this project.
4. Validate in a pull request. Before adopting live infrastructure, pause
   deployments, back up its encrypted state and data, import existing
   resources into the correct root and review a saved plan. Stop on
   unexpected creates, replacements or deletes. An empty state is only
   appropriate for a new project.
5. On `main`, a push or manual dispatch validates the manifest, builds any
   declared images, then runs `infra/` against `app.tfstate` in the dedicated
   R2 bucket. The workflow checks its encrypted saved plan before applying that same
   plan with Railway parallelism set to one. Confirm that each public probe succeeds.

## Deployment inputs

Use repository Actions secrets for credentials and Actions variables for
non-secret configuration. Leave optional inputs unset when unused.

| Feature | Secrets | Variables and behavior |
| --- | --- | --- |
| Deployment | `RAILWAY_TOKEN` with project creation access, plus the five bootstrap secrets | `RAILWAY_REGION` defaults to `us-west2` |
| `build` | `DOCKER_USERNAME` and `DOCKER_PASSWORD` (Docker Hub write token) | Use a lowercase repository name. Make `docker.io/<username>/<repository>-<service>` public. Builds publish `latest` and the Git SHA. Railway pulls the SHA tag. |
| `image` | None for the image | A public image skips the build and keeps its supplied tag or digest. |
| Public hostnames | `CLOUDFLARE_API_TOKEN` with DNS edit and zone read for the project's zones | Set `PRIMARY_ZONE` to the zone name and `ZONE_IDS` to a JSON map such as `{"example.com":"zone-id"}`. Without hostnames, omit both. The map defaults to `{}`. |
| App object storage | The project's `CLOUDFLARE_API_TOKEN` also needs R2 write and account token management for this feature | `BUCKET_NAME` enables a separate R2 data bucket and injects `S3_BUCKET`, `S3_ENDPOINT`, `S3_REGION`, `S3_ACCESS_KEY_ID` and `S3_SECRET_ACCESS_KEY`. Never use the state bucket. |
| PostgreSQL | `PLANETSCALE_ORGANIZATION`, `PLANETSCALE_SERVICE_TOKEN_ID`, `PLANETSCALE_SERVICE_TOKEN` | `DATABASE_NAME` names an existing project-owned PlanetScale database. The root manages its `main` Postgres branch and app role, then injects `DATABASE_URL`. Import an existing branch first. |

### Application secrets and health

Declare secret **names** under each service's `secrets`. A list keeps the
names. An object maps environment variables to secret names. For each name,
add a repository secret and explicitly include it in both the step's `env`
and the jq `$allowed` object in **Configure state and inputs**. Follow
`SESSION_SECRET` in the example. Missing or empty requested secrets fail the
deployment. Omit `secrets` if none are needed. Keep provider and state
credentials out of this mapping.

Choose exactly one of `build` or `image` and specify `port`. A service without
`hostname` is internal. A public service can have `aliases`. Set
`health_path` to the public readiness path (default `/`). Setting
`health_check` to `false` disables Railway's deployment probe only. The workflow
still checks public endpoints after applying. See [the schema](hosting.schema.json)
for Railway options including volumes and replicas. Configure optional OIDC
or telemetry with this project's own credentials. The workflow supplies no
telemetry configuration by default.

The [deployment gate](scripts/review-plan.jq) allows creates, in-place
updates, data reads and unchanged resources. A failed check, unknown action,
deletion, replacement, import, move or state removal stops deployment.
Checks that need computed values still run at apply time. Handle ownership
transfers separately with encrypted backups and an operator-reviewed saved
plan. Keep destruction guards enabled. Never print or upload the JSON plan,
which contains sensitive values.

## Retiring unused credentials

After moving off legacy database, dispatch, registry, DNS or backend inputs, use the
[one-time operator procedure](bootstrap/retire/README.md) to remove the
redundant repository credential copies. A new project can omit that directory
and its validation step.

## Local checks

Run `bash scripts/check-isolation.sh`, `bash scripts/test-plan.sh`, `actionlint`, `tofu fmt -check -recursive`
and `check-jsonschema --schemafile hosting.schema.json hosting.json.example`
(add `hosting.json` if present). The isolation check scans all tracked text
including new workflows. Check runs OpenTofu 1.13.0 with backend initialization
disabled, locked providers and mocks for both roots and both service modules.
See [the workflow](.github/workflows/check.yml) for the commands. These checks
need no live deployment credentials.
