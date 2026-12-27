# First delivery only. Never print the plan, input or credential.
.variables.credential.value as $input |
($input.repository == env.TF_VAR_repository) and .variables.repository.value == env.TF_VAR_repository and
.format_version == "1.2" and .errored == false and (.resource_drift // []) == [] and
(.output_changes // {}) == {} and (.checks | length > 0 and all(.[]; .status == "pass")) and
($inventory | length == 1) and ($inventory[0] |
  (.secrets | type == "array") and .total_count == (.secrets | length) and
  all(.secrets[]; (.name | type == "string" and length > 0 and ascii_upcase != "RAILWAY_RELEASE"))) and
($input == (env.TF_VAR_credential | fromjson)) and
($input.token | type == "string" and length > 0) and
(.resource_changes | length) == 1 and
(.resource_changes[0] |
 .address == "github_actions_secret.release" and .mode == "managed" and
 .type == "github_actions_secret" and .previous_address == null and
 .change.importing == null and .change.before == null and
 .change.actions == ["create"] and .change.after.repository == ($input.repository | split("/")[1]) and
 .change.after.secret_name == "RAILWAY_RELEASE" and .change.after_sensitive.value == true and
 (.change.after.value | fromjson) == $input)
