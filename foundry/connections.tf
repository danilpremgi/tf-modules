# Stages 2 and 3: connects Foundry to Key Vault and the data stores, then turns on agents.

locals {
  connections_api = "2025-06-01"
  caphost_api     = "2025-04-01-preview"

  # Try again when Foundry is busy with another change.
  foundry_retry = { error_message_regex = ["IfMatchPreconditionFailed", "RequestConflict", "CannotDeleteResource", "provisioning state is not terminal", "nested resources exist", "Another operation is (in progress|being performed)"] }
}

# Must be the account's first connection.
resource "azapi_resource" "kv_connection" {
  count = local.stage_account ? 1 : 0

  type      = "Microsoft.CognitiveServices/accounts/connections@${local.connections_api}"
  name      = local.key_vault.name
  parent_id = azurerm_cognitive_account.aif[0].id
  retry     = local.foundry_retry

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

  depends_on = [time_sleep.foundry_kv_role, azurerm_private_endpoint.pep]
}

# Each project's connections to the three data stores, made one at a time to avoid conflicts.
resource "azapi_resource" "connection_cosmos" {
  for_each = local.projects

  type      = "Microsoft.CognitiveServices/accounts/projects/connections@${local.connections_api}"
  name      = "cosmos-${var.workload}-${var.environment}"
  parent_id = azurerm_cognitive_account_project.proj[each.key].id
  retry     = local.foundry_retry

  body = {
    properties = {
      category = "CosmosDb" # Azure's spelling. CosmosDB shows a change in every plan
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
  parent_id = azurerm_cognitive_account_project.proj[each.key].id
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
  parent_id = azurerm_cognitive_account_project.proj[each.key].id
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

# Turns on agents for a project, using those three connections.
# Can't be changed later. Recreating the project loses its agent data.
resource "azapi_resource" "project_capability_host" {
  for_each = local.projects

  type      = "Microsoft.CognitiveServices/accounts/projects/capabilityHosts@${local.caphost_api}"
  name      = "caphost-${each.key}"
  parent_id = azurerm_cognitive_account_project.proj[each.key].id
  retry     = local.foundry_retry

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

# Gets the project's internal ID, which projects.tf needs for a storage role.
data "azapi_resource" "project" {
  for_each = local.projects

  type                   = "Microsoft.CognitiveServices/accounts/projects@${local.connections_api}"
  resource_id            = azurerm_cognitive_account_project.proj[each.key].id
  response_export_values = ["properties.internalId"]
}

# Lets a project's agents call models through APIM.
# UNTESTED: copy the properties from one made in the portal. It must use Entra ID, never a key.
resource "azapi_resource" "apim_connection" {
  for_each = { for p, v in local.projects : p => v if length(v.apim_connection_models) > 0 }

  type      = "Microsoft.CognitiveServices/accounts/projects/connections@${local.connections_api}"
  name      = "apim-agent-models"
  parent_id = azurerm_cognitive_account_project.proj[each.key].id
  retry     = local.foundry_retry

  body = {
    properties = {
      category = "ApiManagement"
      target   = "https://${var.ai_hostname}/ai/${var.apim_scope}/agent-models/openai/v1"
      authType = "AAD"
      metadata = {
        audience = "api://ai-gateway-${var.gateway_environment}"
        models   = jsonencode([for m in each.value.apim_connection_models : { name = m }])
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
