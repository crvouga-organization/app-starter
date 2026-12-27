# Routine deployment has authority over the selected environment only.
variable "manifest" {
  type = any
  validation {
    condition = (
      sha256(jsonencode(var.manifest)) == var.credential.manifest_sha256 &&
      toset(keys(var.manifest.services)) == toset(keys(var.credential.services))
    )
    error_message = "Reconcile a changed manifest and verify its binding in the operator root first."
  }
}
variable "image_tag" {
  type = string
  validation {
    condition     = can(regex("^[a-f0-9]{40}$", var.image_tag))
    error_message = "Deploy a full revision."
  }
}
variable "image_owner" {
  type    = string
  default = ""
  validation {
    condition     = !anytrue([for s in var.manifest.services : can(s.build)]) || can(regex("^[a-z0-9][a-z0-9_-]*$", var.image_owner))
    error_message = "A built image requires its Docker Hub publisher."
  }
}

locals {
  environment_id = nonsensitive(var.credential.environment_id)
  services       = nonsensitive(var.credential.services)
  images = { for name, s in var.manifest.services : name =>
    try(s.image, format("docker.io/%s/%s-%s:%s", var.image_owner, split("/", var.repository)[1], name, var.image_tag))
  }
  connect_image = <<-GRAPHQL
    mutation Image($serviceId: String!, $environmentId: String!, $image: String!) {
      serviceInstanceUpdate(serviceId: $serviceId, environmentId: $environmentId, input: {
        source: { image: $image }
      })
      serviceInstanceDeployV2(serviceId: $serviceId, environmentId: $environmentId)
    }
  GRAPHQL
}
data "graphql_query" "binding" {
  for_each = var.manifest.services
  query_variables = {
    sid = local.services[each.key].id
    eid = local.environment_id
  }
  query = <<-GRAPHQL
    query Scope($sid: String!, $eid: String!) {
      projectToken { id projectId environmentId }
      serviceInstance(serviceId: $sid, environmentId: $eid) {
        serviceId environmentId serviceName
        domains {
          customDomains {
            id domain projectId environmentId serviceId targetPort
            status { verified }
          }
        }
      }
    }
  GRAPHQL
}


locals {
  bindings  = { for name, value in data.graphql_query.binding : name => jsondecode(value.query_response).data }
  instances = { for name, binding in local.bindings : name => binding.serviceInstance }
  domains   = { for name, instance in local.instances : name => { for d in instance.domains.customDomains : d.domain => d } }
}

# The plan gate requires every precondition to pass before applying any mutation.
output "services" {
  value = { for name, service in var.manifest.services : name => {
    hostname    = try(service.hostname, null)
    health_path = try(service.health_path, "/")
    image       = local.images[name]
  } }
  precondition {
    condition = alltrue([for name, service in var.manifest.services : (
      local.bindings[name].projectToken.id == var.credential.token_id &&
      local.bindings[name].projectToken.projectId == var.credential.project_id &&
      local.bindings[name].projectToken.environmentId == local.environment_id &&
      local.instances[name].serviceId == local.services[name].id &&
      local.instances[name].environmentId == local.environment_id &&
      local.instances[name].serviceName == name &&
      sort(keys(local.domains[name])) == sort(keys(local.services[name].domains)) &&
      sort(keys(local.domains[name])) == sort(concat(try([service.hostname], []), [for a in try(service.aliases, []) : a.hostname])) &&
      alltrue([for host, domain in local.domains[name] : (
        domain.id == lookup(local.services[name].domains, host, null) && domain.status.verified &&
        domain.serviceId == local.services[name].id && domain.projectId == var.credential.project_id &&
        domain.environmentId == local.environment_id && domain.targetPort == service.port
      )])
    )])
    error_message = "The scoped credential, service, environment, port or verified routing differs from the operator binding."
  }
}

resource "graphql_mutation" "image" {
  for_each = local.images
  mutation_variables = {
    serviceId     = local.services[each.key].id
    environmentId = local.environment_id
    image         = each.value
  }
  read_query_variables = {
    serviceId     = local.services[each.key].id
    environmentId = local.environment_id
  }
  compute_mutation_keys = {}
  create_mutation       = local.connect_image
  update_mutation       = local.connect_image
  read_query            = <<-GRAPHQL
    query Image($serviceId: String!, $environmentId: String!) {
      serviceInstance(serviceId: $serviceId, environmentId: $environmentId) {
        serviceId
        environmentId
        source {
          image
        }
      }
    }
  GRAPHQL
  # Services are never destroyed (prevent_destroy); deleting this record
  # leaves the deployed image in place.
  delete_mutation = <<-GRAPHQL
    query Keep($serviceId: String!) {
      service(id: $serviceId) {
        id
      }
    }
  GRAPHQL
  delete_mutation_variables = {
    serviceId = local.services[each.key].id
  }
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [create_mutation, delete_mutation]
  }
}
