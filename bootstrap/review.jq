# Only a new backend may use this gate. Read the live repository inventory
# separately because GitHub's secret write API can overwrite existing names.
def names: ["CLOUDFLARE_ACCOUNT_ID", "STATE_ACCESS_KEY_ID", "STATE_BUCKET",
            "STATE_PASSPHRASE", "STATE_SECRET_ACCESS_KEY"];
def address: "github_actions_secret.backend[" + tojson + "]";
def expected: ["terraform_data.deployment", "cloudflare_r2_bucket.state",
               "cloudflare_account_token.state"] + (names | map(address));
def valid:
  .previous_address == null and .change.importing == null and
  (if .mode == "managed" then
    .change.actions == ["create"] and .change.before == null and
    (if .type == "github_actions_secret" then
      .change.after.secret_name as $name |
      .address == ($name | address) and
      .change.after.repository == ($repository | split("/")[1])
    else (.address | startswith("github_actions_secret.") | not) end)
   elif .mode == "data" then
    (.change.actions == ["read"] or .change.actions == ["no-op"])
   else false end);

.errored == false and (.resource_drift // []) == [] and
.variables.repository.value == $repository and
($inventory | length == 1) and
($inventory[0] | .total_count == (.secrets | length) and
  (.secrets | type == "array") and
  all(.secrets[]; (.name | type == "string") and
    ((.name | ascii_upcase) as $name | (names | index($name)) == null))) and
([.resource_changes[] | select(.mode == "managed") | .address] | sort) == (expected | sort) and
all(.resource_changes[]; valid) and
all(.checks[]?; .status == "pass" or .status == "unknown")
