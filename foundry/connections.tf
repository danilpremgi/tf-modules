# Foundry connections and capability hosts, with azapi.
#
# azurerm below 4.60 has no resource for either (connections arrive in 4.81.0, capability hosts in
# none yet), so these are the only azapi resources in the module. Their parents (the account and
# projects) are azurerm resources. Each is tracked on its own, retries on conflicts, and shows
# drift in a plan.

locals {
  connections_api = "2025-06-01"
  caphost_api     = "2025-04-01-preview" # Preview: capability host settings aren't in a GA API version yet

  # Conflicts Foundry returns while another operation runs on the same account.
  foundry_retry = { error_message_regex = ["IfMatchPreconditionFailed", "RequestConflict", "CannotDeleteResource", "provisioning state is not terminal", "nested resources exist", "Another operation is (in progress|being performed)"] }
}

## Stage 2: the account's Key Vault connection

# Must be the FIRST connection on the resource, and only one is allowed. Without it Foundry keeps
# connection secrets in a Microsoft-managed vault outside Clarion's subscription.
# Confirm the properties on the first build against one read back with az rest.
resource "azapi_resource" "kv_connection" {
  count = local.stage_account ? 1 : 0

  type      = "Microsoft.CognitiveServices/accounts/connections@${local.connections_api}"
  name      = local.key_vault.name
  parent_id = azurerm_cognitive_account.foundry[0].id
  retry     = local.foundry_retry

  # The Foundry docs use AccountManagedIdentity for the Key Vault connection; azapi's embedded
  # schema doesn't list it yet. Confirm on the first build.
  schema_validation_enabled = false

  body = {
    properties = {
      category      = "AzureKeyVault"
      target        = local.key_vault.id
      authType      = "AccountManagedIdentity"
      isSharedToAll = true
      metadata = {
        ApiType    = "Azure"
        ResourceId = local.key_vault.id
        location   = var.location
      }
    }
  }

  depends_on = [time_sleep.foundry_kv_role, azurerm_private_endpoint.this]
}

## Stage 3: each project's store connections, one at a time, then its capability host

resource "azapi_resource" "connection_cosmos" {
  for_each = local.projects

  type      = "Microsoft.CognitiveServices/accounts/projects/connections@${local.connections_api}"
  name      = "cosmos-${var.workload}-${var.environment}"
  parent_id = azurerm_cognitive_account_project.this[each.key].id
  retry     = local.foundry_retry

  body = {
    properties = {
      category = "CosmosDB"
      target   = local.cosmos.endpoint
      authType = "AAD"
      metadata = { ApiType = "Azure", ResourceId = local.cosmos.id, location = var.location }
    }
  }

  depends_on = [azurerm_role_assignment.project]
}

resource "azapi_resource" "connection_storage" {
  for_each = local.projects

  type      = "Microsoft.CognitiveServices/accounts/projects/connections@${local.connections_api}"
  name      = "storage-${var.workload}-${var.environment}"
  parent_id = azurerm_cognitive_account_project.this[each.key].id
  retry     = local.foundry_retry

  body = {
    properties = {
      category = "AzureStorageAccount"
      target   = local.storage.blob_endpoint
      authType = "AAD"
      metadata = { ApiType = "Azure", ResourceId = local.storage.id, location = var.location }
    }
  }

  depends_on = [azapi_resource.connection_cosmos]
}

resource "azapi_resource" "connection_search" {
  for_each = local.projects

  type      = "Microsoft.CognitiveServices/accounts/projects/connections@${local.connections_api}"
  name      = "search-${var.workload}-${var.environment}"
  parent_id = azurerm_cognitive_account_project.this[each.key].id
  retry     = local.foundry_retry

  body = {
    properties = {
      category = "CognitiveSearch"
      target   = "https://${local.search.name}.search.windows.net"
      authType = "AAD"
      metadata = { ApiType = "Azure", ApiVersion = "2024-05-01-preview", ResourceId = local.search.id, location = var.location }
    }
  }

  depends_on = [azapi_resource.connection_storage]
}

# Fixed per project: to change its stores, delete and recreate the project.
resource "azapi_resource" "project_capability_host" {
  for_each = local.projects

  type      = "Microsoft.CognitiveServices/accounts/projects/capabilityHosts@${local.caphost_api}"
  name      = "caphost-${each.key}"
  parent_id = azurerm_cognitive_account_project.this[each.key].id
  retry     = local.foundry_retry

  # capabilityHostKind isn't in azapi's embedded schema for the project capability host.
  # Confirm on the first build against one read back with az rest.
  schema_validation_enabled = false

  body = {
    properties = {
      capabilityHostKind       = "Agents"
      threadStorageConnections = [azapi_resource.connection_cosmos[each.key].name]
      storageConnections       = [azapi_resource.connection_storage[each.key].name]
      vectorStoreConnections   = [azapi_resource.connection_search[each.key].name]
    }
  }

  depends_on = [time_sleep.project_roles, azapi_resource.connection_search]
}

# The project's internalId (the prefix of the containers Agent Service creates), which
# azurerm_cognitive_account_project doesn't expose. Read once the project exists.
data "azapi_resource" "project" {
  for_each = local.projects

  type                   = "Microsoft.CognitiveServices/accounts/projects@${local.connections_api}"
  resource_id            = azurerm_cognitive_account_project.this[each.key].id
  response_export_values = ["properties.internalId"]
}

## APIM connection

# Each project's apim-agent-models connection. ILLUSTRATIVE: the properties are NOT confirmed.
# Before using it, create one in the portal with Entra ID authentication, read it back with
# az rest, copy the category, authType and metadata here, then delete it and recreate it from
# Terraform. If the portal only offers a key, STOP: the connection must not use a key.
resource "azapi_resource" "apim_connection" {
  for_each = { for p, v in local.projects : p => v if length(v.apim_connection_models) > 0 }

  type      = "Microsoft.CognitiveServices/accounts/projects/connections@${local.connections_api}"
  name      = "apim-agent-models"
  parent_id = azurerm_cognitive_account_project.this[each.key].id
  retry     = local.foundry_retry

  body = {
    properties = {
      category = "ApiManagement" # confirm
      target   = "https://${var.ai_hostname}/ai/${var.apim_scope}/agent-models/openai/v1"
      authType = "AAD" # confirm: must be Entra ID as the project identity, never a key
      metadata = {
        audience = "api://ai-gateway-${var.gateway_environment}"                           # confirm where the portal puts this
        models   = jsonencode([for m in each.value.apim_connection_models : { name = m }]) # confirm format
      }
    }
  }

  lifecycle {
    precondition {
      condition     = var.ai_hostname != null
      error_message = "ai_hostname must be set before creating APIM connections."
    }
  }

  depends_on = [azapi_resource.project_capability_host]
}
