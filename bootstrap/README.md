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
separate credential for DNS and optional app storage.

In a private Bash session, set the destination and read the secrets silently.
Choose an unused bucket name in the default R2 jurisdiction. Replace the
three example identifiers.

```bash
set +x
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

## Review and apply

```bash
tofu -chdir=bootstrap plan -input=false -out=bootstrap.tfplan
tofu -chdir=bootstrap show bootstrap.tfplan
```

Review the human-readable plan privately. For a new project expect one R2
bucket, one account token and one local `terraform_data` binding. Verify
the destination repository, account and exact bucket. The token should
allow only **Workers R2 Storage Bucket Item Write** on this single bucket.
Stop on an account wildcard, unexpected changes, or any replacement or
deletion. The three resources have `prevent_destroy`. Changes to the
repository, account, bucket or app key require a deliberate migration.

Apply only the reviewed file. Re-plan and review if anything changes.

```bash
tofu -chdir=bootstrap apply -input=false bootstrap.tfplan
```

After a successful apply, back up the encrypted local state off-machine
in protected storage separate from the keys. Verify the backup is readable
with the bootstrap key in an isolated working directory. Keep versioned
backups after each change. Remove the used plan after review and apply.

## Transfer credentials

Confirm that the destination is the intended repository and pause deployments.
Run the entire block together. It verifies the saved repository name and
streams the sensitive output directly to GitHub Actions secrets over stdin.
Never run the raw output command by itself, use JSON plan output, or log
the pipe. Keep the bootstrap key and operator token out of GitHub.

```bash
unset CLOUDFLARE_API_TOKEN TF_VAR_state_passphrase
(
  set -euo pipefail
  test "$(tofu -chdir=bootstrap output -raw repository)" = "$TF_VAR_repository"
  tofu -chdir=bootstrap output -raw github_secrets |
    env -u TF_VAR_bootstrap_passphrase gh secret set --repo "$TF_VAR_repository" -f -
)
```

After the block succeeds, run `unset TF_VAR_bootstrap_passphrase` and verify
the five secret names in repository settings before enabling deployment. They are `CLOUDFLARE_ACCOUNT_ID`,
`STATE_BUCKET`, `STATE_ACCESS_KEY_ID` (account token ID),
`STATE_SECRET_ACCESS_KEY` (SHA-256 of the token value) and `STATE_PASSPHRASE`
(the app key). No repository variable is required for the backend. If the
transfer fails midway, re-load the bootstrap key and repeat the whole transfer
with the same state. Do not create another bucket or regenerate keys.

## Recovery

Pause all writers and keep the existing resources. Restore the last known
good encrypted bootstrap state and its key, reinitialize the pinned root
and check `tofu -chdir=bootstrap output -raw repository`. Re-run the transfer
if repository credentials were lost. For an application-state incident,
restore the matching encrypted `app.tfstate` backup under the same key in the
same bucket through the application's OpenTofu recovery process. Verify
lineage and serial against the live state before restoration. Review a saved
plan with `-parallelism=1` before resuming deployment. Keep regular encrypted
backups of this object independently of the bootstrap state.

GitHub secrets are write-only. A new passphrase cannot decrypt old state.
If the original key or state is missing, stop and recover from backups.
Never apply from an empty directory, replace live resources or remove
destruction guards as a recovery shortcut.
