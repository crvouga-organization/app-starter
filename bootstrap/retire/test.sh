#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
copies=$(jq -cn '
  ["PLANETSCALE_SERVICE_TOKEN_ID","PLANETSCALE_SERVICE_TOKEN","PLANETSCALE_ORGANIZATION"] |
  map({key:.,value:"2026-01-01T12:00:00Z"}) | from_entries')
plan=$(jq -cn --argjson copies "$copies" '
  {errored:false, variables:{repository:{value:"owner/example"},copies:{value:$copies}},
   resource_changes:[$copies | keys[] | . as $name | ("example:"+$name) as $id |
   {mode:"managed",type:"github_actions_secret",address:("github_actions_secret.unused[" + ($name|tojson) + "]"),
    change:{actions:["no-op"],importing:{id:$id},before:{id:$id, secret_name:$name,repository:"example",
    remote_updated_at:"2026-01-01 12:00:00 +0000 UTC"}}}]}')
review() {
  local candidate result=reject
  candidate=$(jq -c "$3" <<<"$plan")
  if jq -e -f review.jq --arg repository owner/example --argjson copies "$copies" --arg phase "$1" <<<"$candidate" >/dev/null; then
    result=allow
  fi
  if [[ $result != "$2" ]]; then echo "Unexpected result for $1 $3" >&2; exit 1; fi
}
review import allow '.'
review retire reject '.'
review import reject '.resource_changes[0].change.actions = ["update"]'
review import reject '.resource_changes[0].change.importing.id = "other"'
plan=$(jq -c '.resource_changes[].change |= (del(.importing) | .actions = ["delete"])' <<<"$plan")
review retire allow '.'
review import reject '.'
review retire reject '.resource_changes |= .[:2]'
review retire reject '.resource_changes += [.resource_changes[0]]'
review retire reject '.resource_changes[0].change.before.repository = "other"'
review retire reject '.resource_changes[0].change.before.remote_updated_at = "2026-01-02 12:00:00 +0000 UTC"'
review retire reject '.resource_changes[0].change.before.secret_name = "STATE_PASSPHRASE"'
review retire reject '.resource_changes[0].change.actions = ["delete","create"]'
review retire reject '.variables.repository.value = "other/example"'
review retire reject '.resource_drift = [.resource_changes[0]]'
review retire reject '.errored = true'
echo "Credential retirement review tests passed."
