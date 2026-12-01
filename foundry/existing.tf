# The existing stores are read with azapi, which sees more of their settings than azurerm data
# sources do, so every check below runs at plan time.
#
# Bring your own: use an existing resource group, Key Vault or agent data store instead of the
# module creating one. Set its ID in var.existing and the module:
#   - doesn't create it, its private endpoint or its diagnostic setting (its owner keeps those)
#   - reads it at plan time, so a wrong ID fails the plan rather than the apply
#   - checks it has public network access disabled and Entra ID only auth
#   - still assigns the roles Foundry needs on it (Key Vault Secrets Officer for the account,
#     the project and pipeline identities' roles on the stores)
#
# The landing zone resources (VNet, subnets, route table, DNS zones, Log Analytics, APIM, firewall)
# are always existing: the module only ever takes their IDs (variables.tf).

data "azurerm_resource_group" "existing" {
  count = local.create.rg ? 0 : 1

  name = var.existing.resource_group_name
}

data "azapi_resource" "existing_cosmos" {
  count = local.create.cosmos ? 0 : 1

  type                   = "Microsoft.DocumentDB/databaseAccounts@2024-11-15"
  resource_id            = var.existing.cosmos_db_id
  response_export_values = ["properties.documentEndpoint", "properties.publicNetworkAccess", "properties.capabilities"]

  lifecycle {
    postcondition {
      condition     = try(self.output.properties.publicNetworkAccess, "") == "Disabled"
      error_message = "The existing Cosmos DB account must have public network access disabled."
    }
    postcondition {
      condition     = contains([for c in try(self.output.properties.capabilities, []) : c.name], "EnableServerless")
      error_message = "The existing Cosmos DB account must be serverless, or projects need 3,000 RU/s each."
    }
  }
}

data "azapi_resource" "existing_storage" {
  count = local.create.storage ? 0 : 1

  type                   = "Microsoft.Storage/storageAccounts@2023-05-01"
  resource_id            = var.existing.storage_account_id
  response_export_values = ["properties.primaryEndpoints.blob", "properties.publicNetworkAccess", "properties.allowSharedKeyAccess"]

  lifecycle {
    postcondition {
      condition     = try(self.output.properties.publicNetworkAccess, "") == "Disabled"
      error_message = "The existing storage account must have public network access disabled."
    }
    postcondition {
      condition     = try(self.output.properties.allowSharedKeyAccess, true) == false
      error_message = "The existing storage account must have shared key access disabled (Entra ID only)."
    }
  }
}

data "azapi_resource" "existing_search" {
  count = local.create.search ? 0 : 1

  type                   = "Microsoft.Search/searchServices@2023-11-01"
  resource_id            = var.existing.search_service_id
  response_export_values = ["properties.publicNetworkAccess", "properties.disableLocalAuth"]

  lifecycle {
    postcondition {
      condition     = lower(try(self.output.properties.publicNetworkAccess, "")) == "disabled"
      error_message = "The existing AI Search service must have public network access disabled."
    }
    postcondition {
      condition     = try(self.output.properties.disableLocalAuth, false) == true
      error_message = "The existing AI Search service must have API keys disabled (Entra ID only)."
    }
  }
}

data "azapi_resource" "existing_key_vault" {
  count = local.create.key_vault ? 0 : 1

  type                   = "Microsoft.KeyVault/vaults@2023-07-01"
  resource_id            = var.existing.key_vault_id
  response_export_values = ["properties.publicNetworkAccess", "properties.enableRbacAuthorization", "properties.enablePurgeProtection"]

  lifecycle {
    postcondition {
      condition     = lower(try(self.output.properties.publicNetworkAccess, "")) == "disabled"
      error_message = "The existing Key Vault must have public network access disabled."
    }
    postcondition {
      condition     = try(self.output.properties.enableRbacAuthorization, false) == true
      error_message = "The existing Key Vault must use the Azure RBAC permission model."
    }
    postcondition {
      condition     = try(self.output.properties.enablePurgeProtection, false) == true
      error_message = "The existing Key Vault must have purge protection on: deleting it breaks the Foundry resource."
    }
  }
}

locals {
  create = {
    rg        = var.existing.resource_group_name == null
    cosmos    = var.existing.cosmos_db_id == null
    storage   = var.existing.storage_account_id == null
    search    = var.existing.search_service_id == null
    key_vault = var.existing.key_vault_id == null
  }

  # One shape for created and existing resources, so the rest of the module doesn't care which.
  rg = local.create.rg ? {
    id   = azurerm_resource_group.ai[0].id
    name = azurerm_resource_group.ai[0].name
    } : {
    id   = data.azurerm_resource_group.existing[0].id
    name = data.azurerm_resource_group.existing[0].name
  }

  cosmos = local.create.cosmos ? {
    id             = azurerm_cosmosdb_account.this[0].id
    name           = azurerm_cosmosdb_account.this[0].name
    resource_group = azurerm_cosmosdb_account.this[0].resource_group_name
    endpoint       = azurerm_cosmosdb_account.this[0].endpoint
    } : {
    id             = var.existing.cosmos_db_id
    name           = split("/", var.existing.cosmos_db_id)[8]
    resource_group = split("/", var.existing.cosmos_db_id)[4]
    endpoint       = data.azapi_resource.existing_cosmos[0].output.properties.documentEndpoint
  }

  storage = local.create.storage ? {
    id            = azurerm_storage_account.this[0].id
    blob_endpoint = azurerm_storage_account.this[0].primary_blob_endpoint
    } : {
    id            = var.existing.storage_account_id
    blob_endpoint = data.azapi_resource.existing_storage[0].output.properties.primaryEndpoints.blob
  }

  search = local.create.search ? {
    id   = azurerm_search_service.this[0].id
    name = azurerm_search_service.this[0].name
    } : {
    id   = var.existing.search_service_id
    name = split("/", var.existing.search_service_id)[8]
  }

  key_vault = local.create.key_vault ? {
    id   = azurerm_key_vault.this[0].id
    name = azurerm_key_vault.this[0].name
    } : {
    id   = var.existing.key_vault_id
    name = split("/", var.existing.key_vault_id)[8]
  }
}
