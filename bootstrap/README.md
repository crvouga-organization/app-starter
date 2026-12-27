# Bootstrap one repository's state

Run this root locally as the operator. Only the release root runs against
R2. This root uses local `bootstrap/terraform.tfstate` and enforces AES-GCM
encryption for state and saved plans with its own PBKDF2 key. Use OpenTofu
1.13.0, Bash and an authenticated GitHub CLI from a trusted workstation.
Run commands from the repository root with tracing and debug logs disabled.

## Prepare

Use a separate local state and independent random keys per repository.
Save both keys in a password manager before planning. Generate 48 random
bytes encoded as 96 lowercase hex characters for each. Never put them in
shell history, tracked files or command arguments. The operator Cloudflare
token needs Workers R2 Storage Write and Account API Tokens Write, including
permission group lookup. Keep that token local. The operator configures DNS and optional app storage
separately. The GitHub provider
uses the operator's local login with repository secret management access.
Keep both operator credentials off the deployment runner.

In a private Bash session, set the destination and read the secrets silently.
Choose an unused bucket name in the default R2 jurisdiction. Replace the
three example identifiers.

```bash
set +x
set -euo pipefail
GITHUB_TOKEN="$(gh auth token --hostname github.com)"
export GITHUB_TOKEN
umask 077
export TF_VAR_repository=owner/repository
export TF_VAR_cloudflare_account_id=0123456789abcdef0123456789abcdef
export TF_VAR_state_bucket=owner-repository-tofu-state
read -rsp 'Operator Cloudflare token: ' CLOUDFLARE_API_TOKEN; echo
read -rsp 'Bootstrap key: ' TF_VAR_bootstrap_passphrase; echo
read -rsp 'Application state key: ' TF_VAR_state_passphrase; echo
export CLOUDFLARE_API_TOKEN TF_VAR_bootstrap_passphrase TF_VAR_state_passphrase
tofu -chdir=bootstrap init -input=false -lockfile=readonly
```

**Existing bucket or prior deployment?** Stop and restore the original keys
and encrypted state first. Back up the current encrypted state files and
bucket contents before changing ownership. For a pre-existing dedicated
bucket outside this state, use the pinned Cloudflare provider's R2 bucket
import into `cloudflare_r2_bucket.state` before planning. Verify the account,
jurisdiction and bucket. Never adopt a bucket belonging to another project.
An imported token cannot recover its one-time value. Recover the bootstrap
backup for an existing managed token. If the token was managed elsewhere,
plan a separate scoped token and retain the old one until cutover is verified.

## Review and apply a new backend

Pause competing releases. OpenTofu writes five repository Actions secrets
directly from this backend. GitHub can overwrite a secret even during a
create operation. Before planning and again before apply, confirm that
none of the five names exist. The gate rejects incomplete metadata and
any existing target name, including case differences.

```bash
metadata=$(mktemp)
trap 'rm -f "$metadata"' EXIT
gh api "repos/$TF_VAR_repository/actions/secrets?per_page=100" > "$metadata"
tofu -chdir=bootstrap plan -input=false -parallelism=1 -out=bootstrap.tfplan
tofu -chdir=bootstrap show -json bootstrap.tfplan |
  jq -e -f bootstrap/review.jq --arg repository "$TF_VAR_repository" \
    --slurpfile inventory "$metadata" >/dev/null
tofu -chdir=bootstrap show bootstrap.tfplan
```

Review the plan privately. Expect exactly one R2 bucket, one account
token, one local `terraform_data` binding and five repository secrets.
Check the destination, account and exact bucket. Require **Workers R2
Storage Bucket Item Write** limited to that bucket. Stop on any wildcard,
unexpected change, replacement or deletion. All eight resources have
destruction protection. Keep the encrypted plan private.

```bash
gh api "repos/$TF_VAR_repository/actions/secrets?per_page=100" |
  cmp - "$metadata"
tofu -chdir=bootstrap apply -input=false -parallelism=1 bootstrap.tfplan
unset CLOUDFLARE_API_TOKEN TF_VAR_state_passphrase GITHUB_TOKEN
```

Back up the encrypted local state in protected storage separate from the
keys. Verify independent recovery and confirm that GitHub lists the
five expected names before enabling deployments. They are
`CLOUDFLARE_ACCOUNT_ID`, `STATE_BUCKET`, `STATE_ACCESS_KEY_ID` (account
token ID), `STATE_SECRET_ACCESS_KEY` (SHA-256 of the one-time token value)
and `STATE_PASSPHRASE` (the application key). The operator key and raw
token stay outside GitHub. Remove the used plan and unset the bootstrap
key after verification. Keep a versioned backup after each change.

If any step fails, compare the encrypted state with the current bucket,
token and secret metadata before planning again. Retain the original
keys. Never apply a fresh bootstrap plan against an existing installation.

## Configure the project

Run from the project checkout, outside CI. Use a new private directory per
project with separate subdirectories for the operator, token and delivery
states. Keep keys separately. Set `OPERATOR` to the absolute path to the
operator directory, then use a clean private shell, `set -euo pipefail`,
`set +x` and `umask 077`. Disable OpenTofu debug logging. Provide these
inputs through protected `TF_VAR_*` environment variables.

| Input | Source |
| --- | --- |
| `state_passphrase` | Independent operator key, different from the release and bootstrap keys |
| `state_bucket` | Exact R2 bucket name from the backend bootstrap |
| `repository`, `project_name`, `image_prefix` | Full owner/repository, dedicated Railway project name and lowercase repository name |
| `image_owner`, `image_tag` | Docker namespace and published full commit SHA. Use an empty namespace if all services are prebuilt. |
| `railway_token` | Local operator access to create or manage this project |
| `cloudflare_account_id`, `cloudflare_api_token` | Project account and authority for only the required DNS zones and optional storage |
| `zones`, `primary_zone` | Zone name to ID map and its primary key for public services |
| `postgres_organization`, `planetscale_service_token_id`, `planetscale_service_token` | Database operator settings. Use empty strings for unused required inputs. |
| `app_secrets`, `otel` | Runtime values from this project's own protected storage and optional dedicated telemetry configuration |

If using PostgreSQL, set `database_name` to a dedicated PlanetScale database.
Import an existing main branch before applying. The root manages its app
role and injects `DATABASE_URL`. Set `bucket_name` for a separate application
data bucket and scoped S3 variables. The deployment state bucket must never
hold application objects. Validate the manifest against its schema first.

```bash
export TF_DATA_DIR="$OPERATOR/tofu"
export TF_VAR_manifest="$(jq -c . hosting.json)"
tofu -chdir=infra init -input=false -lockfile=readonly \
  -backend-config="path=$OPERATOR/infra.tfstate"
tofu -chdir=infra plan -input=false -parallelism=1 -out="$OPERATOR/infra.tfplan"
tofu -chdir=infra show "$OPERATOR/infra.tfplan"
```

Review all resources, environment settings, records, ports and permissions
privately. Stop on unexpected changes. Apply the saved plan once with
`tofu -chdir=infra apply -input=false -parallelism=1 "$OPERATOR/infra.tfplan"`.
Confirm the running service IDs, verified domains, DNS answers and database
and object access where enabled. Check an independent restore and a no-change
plan. Save the nonsecret binding with
`tofu -chdir=infra output -json release_binding > "$OPERATOR/binding.json"`.
Record the repository, project, environment, service and domain IDs against
live readback. Do not copy any runtime values into this file.

## Issue and deliver access

Use the [token procedure](railway/README.md) in a separate shell and state
directory. Match the project and environment to the binding. Verify the
token ID independently and restore the encrypted issuance state. Keep the
issued value in memory. Never retry issuance to recover a missing value.

For first delivery, use a new private `ACCESS` directory and another independent
`TF_VAR_operator_key`. Supply `TF_VAR_repository` and the verified `TOKEN_ID`.
From the initialized token root with its original key, set the credential
without writing a plaintext file, then return to the repository root.

```bash
set -euo pipefail
set +x
umask 077
TF_VAR_credential="$(tofu show -json "$PRIVATE/token.tfstate" |
  jq -ce --slurpfile binding "$OPERATOR/binding.json" --arg id "$TOKEN_ID" '
    .values.root_module.resources | select(length == 1) | .[0] |
    select(.address == "railwaytoken_project.release" and .sensitive_values.token == true) |
    .values | select(.id == $id and .project_id == $binding[0].project_id and
      .environment_id == $binding[0].environment_id and (.token | length > 0)) |
    $binding[0] + {token_id: .id, token: .token}')"
export TF_VAR_credential
cd ../..
unset RAILWAY_API_TOKEN
read -rsp 'Independent delivery key: ' TF_VAR_operator_key; echo
GITHUB_TOKEN="$(gh auth token --hostname github.com)"
export TF_VAR_operator_key GITHUB_TOKEN TF_DATA_DIR="$ACCESS/tofu"
test ! -e "$ACCESS/access.tfstate"
tofu -chdir=bootstrap/access init -input=false -lockfile=readonly \
  -backend-config="path=$ACCESS/access.tfstate"
gh api "repos/$TF_VAR_repository/actions/secrets?per_page=100" > "$ACCESS/before.json"
tofu -chdir=bootstrap/access plan -input=false -parallelism=1 -out="$ACCESS/access.tfplan"
tofu -chdir=bootstrap/access show -json "$ACCESS/access.tfplan" |
  jq -e -f bootstrap/access/review.jq --slurpfile inventory "$ACCESS/before.json" >/dev/null
tofu -chdir=bootstrap/access show "$ACCESS/access.tfplan"
```

Expect exactly one new `RAILWAY_RELEASE` secret for this repository with a
sensitive value. Before applying, recheck the same complete metadata. Reject
an existing entry even if its case differs.

```bash
gh api "repos/$TF_VAR_repository/actions/secrets?per_page=100" | cmp - "$ACCESS/before.json"
tofu -chdir=bootstrap/access apply -input=false -parallelism=1 "$ACCESS/access.tfplan"
tofu -chdir=bootstrap/access plan -input=false -parallelism=1 \
  -detailed-exitcode -out="$ACCESS/verify.tfplan"
unset TF_VAR_credential TF_VAR_operator_key GITHUB_TOKEN TF_DATA_DIR
```

Verify the added name, all other timestamps and the encrypted backup. Restore
it independently. Check that the first deployment matches the expected SHA
or prebuilt digest and that all health checks pass. Confirm the new encrypted
release state is recoverable from a separate backup.

For a changed manifest or rotated token, restore the existing delivery state
and use a separately reviewed update plan. Verify the prior repository, secret
name, token ID and unchanged service identities against your change record.
Require exactly the intended in-place credential change. The first-delivery
gate deliberately refuses updates. Keep the old token until the replacement
has passed deployment and restore checks. Never revoke an account credential
when removing a redundant repository copy.

## Recovery

Pause all writers and keep the existing resources. Restore the last known
good encrypted bootstrap state and its key, reinitialize the pinned root
and check `tofu -chdir=bootstrap output -raw repository`. If repository secrets were lost,
review a saved plan against that restored state for exactly the missing
entries. For an application-state incident,
restore the matching encrypted `release.tfstate` backup under the same key in the
same bucket through the release root's OpenTofu recovery process. Verify
lineage and serial against the live state before restoration. Review a saved
plan with `-parallelism=1` before resuming deployment. Keep regular encrypted
backups of this object independently of the bootstrap state.

GitHub secrets are write-only. A new passphrase cannot decrypt old state.
If the original key or state is missing, stop and recover from backups.
Never apply from an empty directory, replace live resources or remove
destruction guards as a recovery shortcut.
