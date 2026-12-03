## Placement

variable "location" {
  type        = string
  description = "Azure region. Fixed for the Foundry resource"
  default     = "uksouth"
}

variable "location_short" {
  type        = string
  description = "Short region code used in private endpoint names, e.g. ukso"
  default     = "ukso"
}

variable "workload" {
  type        = string
  description = "Workload code used in names: ai (a team's non-prod resource), aiint (Prod internal), aires (Prod resident)"
}

variable "environment" {
  type        = string
  description = "departmentEnvironment in names, e.g. itdev"
}

variable "names" {
  description = <<-EOT
    Resource names that don't follow one pattern, from the Clarion naming convention.
    foundry_account is always needed. The others only for resources the module creates: leave out
    any that are in var.existing.
  EOT
  type = object({
    foundry_account = string # Also the custom subdomain (fixed)
    resource_group  = optional(string)
    cosmos          = optional(string)
    storage         = optional(string)
    search          = optional(string)
    key_vault       = optional(string)
  })

  validation {
    condition = alltrue([
      var.names.resource_group != null || var.existing.resource_group_name != null,
      var.names.cosmos != null || var.existing.cosmos_db_id != null,
      var.names.storage != null || var.existing.storage_account_id != null,
      var.names.search != null || var.existing.search_service_id != null,
      var.names.key_vault != null || var.existing.key_vault_id != null,
    ])
    error_message = "Give a name in var.names, or an existing resource in var.existing, for each of resource_group, cosmos, storage, search and key_vault."
  }
}

variable "existing" {
  description = <<-EOT
    Existing resources to use instead of creating new ones (bring your own). Leave a field null
    to have the module create that resource. See existing.tf for what the module checks and does.
      resource_group_name  the resource group for the Foundry account, projects and new resources
      key_vault_id         the Key Vault for the account's Key Vault connection
      cosmos_db_id         thread storage. Must be serverless
      storage_account_id   file storage
      search_service_id    vector stores
    Each must be in the same subscription and region, with public access off and Entra ID auth.
    It keeps its own private endpoint and diagnostics: the module doesn't create them.
  EOT
  type = object({
    resource_group_name = optional(string)
    key_vault_id        = optional(string)
    cosmos_db_id        = optional(string)
    storage_account_id  = optional(string)
    search_service_id   = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for id in [var.existing.key_vault_id, var.existing.cosmos_db_id, var.existing.storage_account_id, var.existing.search_service_id] :
      id == null || can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/[^/]+/[^/]+/[^/]+$", id))
    ])
    error_message = "Each existing ID must be a full resource ID: /subscriptions/.../resourceGroups/.../providers/.../<name>."
  }
}

variable "tags" {
  description = "Tags applied to every resource and the resource group."
  type        = map(string)
}

## Build stage

variable "build_stage" {
  description = <<-EOT
    How far the build has got. Raise it one at a time, checking each gate:
      1 = resource group, Cosmos DB, Storage, AI Search, Key Vault, private endpoints
          GATE: every private endpoint name resolves to a private IP
      2 = Foundry resource and its private endpoint, Key Vault connection and role
      3 = projects, their roles, connections and project capability hosts
          (the first time the agent subnet has to reach the stores)
      4 = data-plane roles that need the capability host to exist, and the guardrail policy
    Model deployments are controlled by var.model_deployments, at stage 4 only.
  EOT
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 2, 3, 4], var.build_stage)
    error_message = "build_stage must be 1, 2, 3 or 4."
  }
}

## Existing resources, from the team's landing zone

variable "agent_subnet_id" {
  description = <<-EOT
    Resource ID of the agent subnet, delegated to Microsoft.App/environments (fixed). One per
    Foundry resource: agent subnets can't be shared. /26 in non-prod, /24 in Prod.
  EOT
  type        = string

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.agent_subnet_id))
    error_message = "agent_subnet_id must be a subnet resource ID."
  }
}

variable "private_endpoint_subnet_id" {
  description = "Resource ID of the subnet for every private endpoint (the spoke's infrastructure subnet)."
  type        = string

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.private_endpoint_subnet_id))
    error_message = "private_endpoint_subnet_id must be a subnet resource ID."
  }
}

variable "foundry_private_endpoint_ip" {
  description = "First of THREE consecutive static IPs for pep-aif-*, e.g. 10.0.0.250 uses .250, .251 and .252. All three must be free in the private endpoint subnet, and allowed by the NSG and firewall rules."
  type        = string

  validation {
    condition     = can(cidrhost("${var.foundry_private_endpoint_ip}/32", 0)) && try(tonumber(split(".", var.foundry_private_endpoint_ip)[3]) <= 252, false)
    error_message = "foundry_private_endpoint_ip must be an IPv4 address ending in 252 or lower, because the next two addresses are used too."
  }
}

variable "log_analytics_workspace_id" {
  description = "Resource ID of the team's Log Analytics workspace for diagnostics."
  type        = string
}

variable "private_dns_zone_ids" {
  description = <<-EOT
    Private DNS zone IDs in Sub-Connectivity-001, keyed by zone name. Leave empty when the private
    endpoint DNS policy creates the zone groups. Terraform then ignores them.
  EOT
  type        = map(string)
  default     = {}
}

## Access

# People's roles (Cloud Infrastructure group: Foundry User standing, Account Owner eligible) are
# assigned through PIM, not Terraform.

variable "apim_principal_id" {
  description = <<-EOT
    Object ID of the managed identity of the team's APIM instance that fronts this Foundry
    resource. It gets Foundry User on the account and Foundry Agent Consumer on projects with
    published_by_apim. Null until the APIM instance exists.
  EOT
  type        = string
  default     = null
}

## Data stores

variable "zone_redundant" {
  description = "Zone-redundant Cosmos DB and ZRS storage. true in Prod. Fixed after creation. Confirm that serverless Cosmos DB supports zone redundancy in UK South before using it."
  type        = bool
  default     = false
}

variable "search" {
  description = "AI Search size. Basic with one replica in non-prod. Prod needs Standard with at least 2 replicas for zone redundancy and its SLA."
  type = object({
    sku             = optional(string, "basic")
    replica_count   = optional(number, 1)
    partition_count = optional(number, 1)
  })
  default = {}
}

## Projects

variable "projects" {
  description = <<-EOT
    Project name => settings. The platform check project is created at build. Use case projects
    are added when each use case is onboarded.
      apim_connection_models: deployments the project may use through its apim-agent-models
        connection. Empty = no connection. Only set once the connection's properties are
        confirmed (it must use Entra ID, never a key).
      published_by_apim: APIM's identity gets Foundry Agent Consumer on this project.
      application_insights: (v1.1.0) key of an entry in var.application_insights. The project gets
        a connection to that Application Insights, so its agent traces go there. A use case's Dev
        and Test projects normally share one.
      role_assignments: (v1.1.0) extra roles on this project only, e.g. the use case's pipeline
        identity as Foundry User. role is "foundry_user", "foundry_agent_consumer" or a role
        definition GUID. Key each one with a stable name.
  EOT
  type = map(object({
    display_name           = optional(string)
    description            = optional(string, "")
    apim_connection_models = optional(list(string), [])
    published_by_apim      = optional(bool, false)
    application_insights   = optional(string)
    role_assignments = optional(map(object({
      principal_id   = string
      role           = optional(string, "foundry_user")
      principal_type = optional(string, "ServicePrincipal")
      description    = optional(string)
    })), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for p in values(var.projects) : p.application_insights == null || contains(keys(var.application_insights), coalesce(p.application_insights, "-"))
    ])
    error_message = "Each project's application_insights must be a key of var.application_insights."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.projects) : [
        for r in values(p.role_assignments) :
        contains(["foundry_user", "foundry_agent_consumer"], r.role) || can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", r.role))
      ]
    ]))
    error_message = "role must be \"foundry_user\", \"foundry_agent_consumer\" or a role definition GUID."
  }

  validation {
    condition = alltrue(flatten([
      for p in values(var.projects) : [
        for r in values(p.role_assignments) : contains(["ServicePrincipal", "User", "Group"], r.principal_type)
      ]
    ]))
    error_message = "principal_type must be ServicePrincipal, User or Group."
  }
}

variable "application_insights" {
  description = <<-EOT
    (v1.1.0) Application Insights to create, one per use case, keyed by a short use case name.
    Projects point at one with their application_insights field. Each is workspace-based, in
    var.log_analytics_workspace_id, and created from build stage 3.
      name: e.g. appi-<usecase>-<env>-uks
      retention_in_days: 30 to 730
  EOT
  type = map(object({
    name              = string
    retention_in_days = optional(number, 90)
  }))
  default = {}

  validation {
    condition     = alltrue([for a in values(var.application_insights) : contains([30, 60, 90, 120, 180, 270, 365, 550, 730], a.retention_in_days)])
    error_message = "retention_in_days must be one of 30, 60, 90, 120, 180, 270, 365, 550 or 730."
  }
}

variable "ai_hostname" {
  description = "Clarion-owned AI hostname on APIM. Needed only for APIM connections."
  type        = string
  default     = null
}

variable "apim_scope" {
  description = "APIM scope for this Foundry resource, e.g. itdev-ai. Matches the APIM scope stack."
  type        = string
}

variable "gateway_environment" {
  description = "nonprod or prod. Matches the AI gateway app registration api://ai-gateway-<env>."
  type        = string
}

## Models

variable "guardrail_policy_name" {
  type    = string
  default = "raip-clarion-baseline"
}

variable "model_deployments" {
  description = "Deployment name => settings. Version pinned, no auto-upgrade, guardrail policy on every one."
  type = map(object({
    model    = string
    version  = string
    sku_name = optional(string, "Standard") # Standard = Regional Standard
    capacity = number                       # thousands of TPM
  }))
  default = {}

  validation {
    condition     = alltrue([for d in values(var.model_deployments) : contains(["Standard", "GlobalStandard"], d.sku_name)])
    error_message = "sku_name must be Standard (Regional Standard) or GlobalStandard."
  }
}

variable "role_propagation_wait" {
  description = "Wait after role assignments before creating capability hosts. Raise it if capability hosts fail with authorisation errors."
  type        = string
  default     = "120s"
}
