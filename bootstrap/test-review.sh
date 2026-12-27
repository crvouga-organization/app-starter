#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
plan=$(jq -nc '
  {errored:false,variables:{repository:{value:"owner/app"}},checks:[{status:"pass"}],
   resource_changes: (
    (["terraform_data.deployment","cloudflare_r2_bucket.state","cloudflare_account_token.state"]
      | map({address:.,type:(split(".")[0]),mode:"managed",change:{actions:["create"]}})) +
    (["CLOUDFLARE_ACCOUNT_ID","STATE_ACCESS_KEY_ID","STATE_BUCKET","STATE_PASSPHRASE","STATE_SECRET_ACCESS_KEY"]
      | map({address:("github_actions_secret.backend[" + tojson + "]"),
             type:"github_actions_secret",mode:"managed",
             change:{actions:["create"],after:{secret_name:.,repository:"app"}}}))) }')
check() {
  local result=reject
  if jq "$2" <<<"$plan" | jq -e -f review.jq --arg repository owner/app \
    --argjson inventory "[$3]" >/dev/null; then result=allow; fi
  if [[ "$result" != "$1" ]]; then
    echo "Expected $1 for $2, got $result" >&2
    exit 1
  fi
}
empty='{"total_count":0,"secrets":[]}'
check allow '.' "$empty"
check allow '.' '{"total_count":1,"secrets":[{"name":"UNRELATED"}]}'
check reject '.' '{"total_count":1,"secrets":[]}'
check reject '.' '{"total_count":1,"secrets":[{"name":"state_passphrase"}]}'
check reject '.' '{"total_count":1,"secrets":[{"name":"STATE_BUCKET"}]}'
check reject '.' '{}'
for edit in '.variables.repository.value="different/app"' '.errored=true' '.checks[0].status="fail"' \
  'del(.resource_changes[1])' 'del(.resource_changes[3])' '.resource_changes += [.resource_changes[3]]' \
  '.resource_changes[3].change.after.secret_name="OTHER"' '.resource_changes[4].change.after.repository="other"' \
  '.resource_changes[4].change.actions=["update"]' '.resource_changes[5].change.actions=["delete","create"]' \
  '.resource_changes[6].change.importing.id="imported"' '.resource_changes[0].previous_address="old"'; do
  check reject "$edit" "$empty"
done
echo "Fresh backend review tests passed."
