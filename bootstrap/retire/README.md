# Retire unused PlanetScale inputs

This one-time operator task is only for a project that no longer needs a database. Normal bootstrap and deployment never invoke it. It removes the repository's three obsolete Actions secret copies. It cannot revoke the original provider credential or change another repository.

1. Confirm the exact repository and default revision. Inspect all workflows, composite actions, dynamic lookups, reusable workflow calls and release branches. Stop if anything still needs these values or if the current provider credential is not recoverable by its owner. GitHub cannot export repository secret values.
2. Use a separate private working directory and independent random passphrase for each repository. Authenticate through the operator's `GITHUB_TOKEN` environment. Set `TF_VAR_repository` to the full owner/name and `TF_VAR_copies` to a JSON map from the three secret names to their independently verified GitHub `updated_at` timestamps. Set `TF_VAR_passphrase`. Keep metadata, state and plans out of Git.
3. Initialize with `tofu init -lockfile=readonly -backend-config="path=$PRIVATE/retire.tfstate"`. Save and review these two plans separately. The first imports metadata only. The empty value in the configuration satisfies the provider's required input. The guard prohibits creating or writing a secret. The second plan removes only the same three objects. Never apply a regular creation plan.

```bash
set -euo pipefail
review() {
  tofu show -json "$PRIVATE/$1.tfplan" | jq -e -f review.jq \
    --arg repository "$TF_VAR_repository" --argjson copies "$TF_VAR_copies" \
    --arg phase "$1" >/dev/null
}
tofu plan -parallelism=1 -out="$PRIVATE/import.tfplan"
review import
tofu apply -parallelism=1 "$PRIVATE/import.tfplan"
tofu plan -destroy -parallelism=1 -out="$PRIVATE/retire.tfplan"
review retire
```

4. Recheck the default revision and live metadata immediately before applying. Stop on any difference. Back up the encrypted state and plans. Apply the reviewed retirement plan with `tofu apply -parallelism=1 "$PRIVATE/retire.tfplan"`. Confirm only the three approved copies disappeared, all other names and timestamps stayed the same, and the service still responds. Retain the encrypted evidence, then retire this working directory. For interrupted operations inspect the exact state and remaining metadata before making a new plan.
