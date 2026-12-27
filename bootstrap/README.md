# Bootstrap one repository's state

Run this root locally as the operator. Only the application root runs against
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
permission group lookup. Keep that token local. The deploy workflow uses a
separate credential for DNS and optional app storage. The GitHub provider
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

## Recovery

Pause all writers and keep the existing resources. Restore the last known
good encrypted bootstrap state and its key, reinitialize the pinned root
and check `tofu -chdir=bootstrap output -raw repository`. If repository secrets were lost,
review a saved plan against that restored state for exactly the missing
entries. For an application-state incident,
restore the matching encrypted `app.tfstate` backup under the same key in the
same bucket through the application's OpenTofu recovery process. Verify
lineage and serial against the live state before restoration. Review a saved
plan with `-parallelism=1` before resuming deployment. Keep regular encrypted
backups of this object independently of the bootstrap state.

GitHub secrets are write-only. A new passphrase cannot decrypt old state.
If the original key or state is missing, stop and recover from backups.
Never apply from an empty directory, replace live resources or remove
destruction guards as a recovery shortcut.


## Railway access for an existing environment

The [project token root](railway/README.md) issues and verifies a credential for
one existing environment in a separate encrypted operator state. It also handles
explicit revocation by verified token ID. The bootstrap and current deployment
workflow do not call it. A project token requires a release client that uses
`Project-Access-Token`. Never put it in a bearer-token input.
