# Run alongside review-plan.jq. Validate each target independently of plan outputs.
def target($name; $service):
  { hostname: $service.hostname, health_path: ($service.health_path // "/"),
    image: ($service.image // ("docker.io/" + env.TF_VAR_image_owner + "/" +
      (env.TF_VAR_repository | split("/")[1]) + "-" + $name + ":" + env.TF_VAR_image_tag)) };

.variables.credential.value as $binding |
$manifest[0].services as $services |
.planned_values.outputs.services.value as $expected |
.format_version == "1.2" and .errored == false and
($manifest | length) == 1 and .variables.manifest.value == $manifest[0] and
.variables.repository.value == env.TF_VAR_repository and
.variables.image_tag.value == env.TF_VAR_image_tag and
.variables.image_owner.value == env.TF_VAR_image_owner and
$binding == (env.TF_VAR_credential | fromjson) and
$binding.repository == env.TF_VAR_repository and
($binding.services | keys) == ($services | keys) and
($services | length) > 0 and
(.planned_values.outputs | keys) == ["services"] and
($expected | keys) == ($services | keys) and
(.checks | length > 0 and all(.[]; .status == "pass") and
 any(.[]; .address.to_display == "output.services")) and
(.resource_drift // []) == [] and
([.resource_changes[].index] | sort) == ($services | keys) and
all(.resource_changes[];
  .index as $name | .change.after as $after |
  {environmentId: $binding.environment_id, serviceId: $binding.services[$name].id} as $ids |
  $expected[$name] == target($name; $services[$name]) and
  .mode == "managed" and .type == "graphql_mutation" and
  .address == ("graphql_mutation.image[" + ($name | tojson) + "]") and
  (.change.actions == ["no-op"] or .change.actions == ["create"] or .change.actions == ["update"]) and
  .change.importing == null and .previous_address == null and
  (.change.before == null or .change.before.read_query_variables == $ids) and
  $after.read_query_variables == $ids and
  $after.mutation_variables == ($ids + {image: $expected[$name].image}) and
  ($after.mutation_variables.image | type == "string" and length > 0))
