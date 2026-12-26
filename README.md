# app-starter

A sovereign starting point for a repository that hosts itself. Everything
here belongs to the repository that copies it: its own Railway project,
its own PlanetScale database, its own R2 bucket, its own DNS records, its
own OpenTofu state, and its own deploy workflow. Nothing is read from,
written to, or delegated to any other repository — no shared Vault, no
shared `platform` secrets, no reusable workflow from another repo.

## Adopt it

1. Use this repository as a template (GitHub: **Use this template**), or
   copy `hosting.json.example` → `hosting.json`, `infra/`, and
   `.github/workflows/deploy.yml` into your repository.
2. One-time state bootstrap, by the operator (needs an account-level
   Cloudflare token with R2 write):
   ```sh
   CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=... STATE_BUCKET=<owner>-<repo>-tofu-state \
     bash scripts/bootstrap-state.sh
   ```
   Save the printed values as this repository's GitHub secrets. Then set:
   - Secrets: `RAILWAY_TOKEN`, `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`,
     `PLANETSCALE_SERVICE_TOKEN_ID`, `PLANETSCALE_SERVICE_TOKEN`,
     `PLANETSCALE_ORGANIZATION`, plus one secret per name in `hosting.json`'s
     `secrets` (e.g. `SESSION_SECRET`).
   - Variables: `PRIMARY_ZONE` (zone name), `ZONE_IDS` (JSON
     `{"example.com": "<zone id>"}`), `DATABASE_NAME` (or empty),
     `BUCKET_NAME` (or empty), `RAILWAY_REGION` (default `us-west2`).
3. In `.github/workflows/deploy.yml`, in the **Build app secrets** step,
   add one env line per secret named in `hosting.json` and include it in
   the `jq` output. Secrets never enter `hosting.json`; only their names do.
4. Push to `main`. The workflow validates the manifest, builds images to
   GHCR, plans and applies `infra/`, then probes public health paths.

## `hosting.json`

See `hosting.json.example`. Fields: `build` or `image` (exactly one),
`hostname`, `aliases`, `port`, `health_check`, `health_path`, `env`,
`secrets`, `observability` (default `true`), `railway`
(`replicas`, `sleep`, `volume`, `start_command`, `draining_seconds`,
`health_timeout_seconds`).

- `secrets` names come from this repository's GitHub secrets only.
- `DATABASE_URL` and `S3_*` are injected by `infra/` when `DATABASE_NAME` /
  `BUCKET_NAME` are set — they are never declared as `platform` values.
- Auth (OIDC) is configured by the application itself with its own
  provider instance and credentials, stored as ordinary secrets.

## Guarantees (and how to prove them)

- No file references another repository, a shared Vault, or a `platform`
  document:
  ```sh
  grep -rn 'crvouga-organization/personal\|secret/platform\|secret/apps' \
    infra scripts hosting.json.example .github/workflows/deploy.yml
  # expect: no matches
  ```
- State is encrypted (OpenTofu AES-GCM, PBKDF2 passphrase from
  `STATE_PASSPHRASE`) and lives only in this repository's own R2 bucket.
- Deploys never delete or replace: remove a service from `hosting.json`
  and the plan still applies the remaining services; retiring a service
  is a reviewed `tofu destroy` of this repository's own state.
