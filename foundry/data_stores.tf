# Build stage 1: resource group, the agent data stores and
# Key Vault, each with public access and local auth disabled and a private endpoint.
# Databases and containers are NOT created here. Agent Service creates them with each project's
# capability host.

resource "azurerm_resource_group" "ai" {
  count = local.create.rg ? 1 : 0

  name     = var.names.resource_group
  location = var.location
  tags     = var.tags
}

# Cosmos DB for NoSQL, serverless. Serverless to provisioned is one way
# only, so capabilities must never change here.
resource "azurerm_cosmosdb_account" "this" {
  count = local.create.cosmos ? 1 : 0

  name                          = var.names.cosmos
  location                      = var.location
  resource_group_name           = local.rg.name
  offer_type                    = "Standard"
  kind                          = "GlobalDocumentDB"
  public_network_access_enabled = false
  local_authentication_disabled = true
  tags                          = var.tags

  capabilities {
    name = "EnableServerless"
  }

  consistency_policy {
    consistency_level = "Session"
  }

  geo_location {
    location          = var.location
    failover_priority = 0
    zone_redundant    = var.zone_redundant # fixed
  }

  backup {
    type = "Continuous"
    tier = "Continuous7Days"
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [capabilities] # Terraform must never trigger the one-way capacity change
  }
}

resource "azurerm_storage_account" "this" {
  count = local.create.storage ? 1 : 0

  name                            = var.names.storage
  location                        = var.location
  resource_group_name             = local.rg.name
  account_kind                    = "StorageV2"
  account_tier                    = "Standard"
  account_replication_type        = local.storage_replication
  min_tls_version                 = "TLS1_2"
  public_network_access_enabled   = false
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
  is_hns_enabled                  = false
  tags                            = var.tags

  blob_properties {
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_search_service" "this" {
  count = local.create.search ? 1 : 0

  name                          = var.names.search
  location                      = var.location
  resource_group_name           = local.rg.name
  sku                           = var.search.sku
  replica_count                 = var.search.replica_count
  partition_count               = var.search.partition_count
  public_network_access_enabled = false
  local_authentication_enabled  = false # Entra ID only
  tags                          = var.tags
}

resource "azurerm_key_vault" "this" {
  count = local.create.key_vault ? 1 : 0

  name                          = var.names.key_vault
  location                      = var.location
  resource_group_name           = local.rg.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  soft_delete_retention_days    = 90
  purge_protection_enabled      = true
  public_network_access_enabled = false
  tags                          = var.tags

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }

  lifecycle {
    prevent_destroy = true # Deleting the vault breaks the Foundry resource
  }
}

# The Terraform service connection's roles. Microsoft needs these on the identity that provisions
# the capability settings.
resource "azurerm_role_assignment" "deployer_cosmos_operator" {
  scope              = local.cosmos.id
  role_definition_id = local.role_def.cosmos_db_operator
  principal_id       = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "deployer_blob_contributor" {
  scope              = local.storage.id
  role_definition_id = local.role_def.storage_blob_data_contributor
  principal_id       = data.azurerm_client_config.current.object_id
}

## Private endpoints, all in the private endpoint subnet and the Foundry resource group.

locals {
  # Only for the stores this module creates. An existing store keeps its own private endpoint.
  private_endpoints = merge(
    { for k, v in {
      cosno = { create = local.create.cosmos, resource_id = local.cosmos.id, subresource = "Sql", zones = ["privatelink.documents.azure.com"], ip = null }
      st    = { create = local.create.storage, resource_id = local.storage.id, subresource = "blob", zones = ["privatelink.blob.core.windows.net"], ip = null }
      srch  = { create = local.create.search, resource_id = local.search.id, subresource = "searchService", zones = ["privatelink.search.windows.net"], ip = null }
      kv    = { create = local.create.key_vault, resource_id = local.key_vault.id, subresource = "vault", zones = ["privatelink.vaultcore.azure.net"], ip = null }
    } : k => v if v.create },
    local.stage_account ? {
      aif = {
        resource_id = azurerm_cognitive_account.foundry[0].id
        subresource = "account"
        zones       = ["privatelink.cognitiveservices.azure.com", "privatelink.openai.azure.com", "privatelink.services.ai.azure.com"]
        ip          = var.foundry_private_endpoint_ip # Named in the landing zone NSGs and hub firewall rules
      }
    } : {}
  )
}

resource "azurerm_private_endpoint" "this" {
  for_each = local.private_endpoints

  name                          = "pep-${each.key}-${var.workload}-${var.environment}-${local.location_short}-001"
  location                      = var.location
  resource_group_name           = local.rg.name
  subnet_id                     = var.private_endpoint_subnet_id
  custom_network_interface_name = "pep-${each.key}-${var.workload}-${var.environment}-${local.location_short}-001-nic"
  tags                          = var.tags

  private_service_connection {
    name                           = "pep-${each.key}-${var.workload}-${var.environment}-${local.location_short}-001"
    private_connection_resource_id = each.value.resource_id
    subresource_names              = [each.value.subresource]
    is_manual_connection           = false
  }

  dynamic "ip_configuration" {
    for_each = each.value.ip == null ? [] : [each.value.ip]
    content {
      name               = "default"
      private_ip_address = ip_configuration.value
      subresource_name   = each.value.subresource
      member_name        = "default" # To confirm for the "account" sub-resource on the first build
    }
  }

  dynamic "private_dns_zone_group" {
    for_each = length(var.private_dns_zone_ids) == 0 ? [] : [1]
    content {
      name                 = "default"
      private_dns_zone_ids = [for z in each.value.zones : var.private_dns_zone_ids[z]]
    }
  }

  lifecycle {
    # Azure Policy adds the private DNS zone group, as for other private endpoints.
    ignore_changes = [tags, private_dns_zone_group]
  }
}

## Diagnostics, all to the Log Analytics workspace (var.log_analytics_workspace_id).

locals {
  # Only for the stores this module creates. An existing store keeps its owner's diagnostics.
  diagnostics = merge(
    { for k, v in {
      cosno = { create = local.create.cosmos, id = local.cosmos.id }
      st    = { create = local.create.storage, id = "${local.storage.id}/blobServices/default" }
      srch  = { create = local.create.search, id = local.search.id }
      kv    = { create = local.create.key_vault, id = local.key_vault.id }
    } : k => v.id if v.create },
    local.stage_account ? { aif = azurerm_cognitive_account.foundry[0].id } : {}
  )
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  for_each = local.diagnostics

  name                       = "diag-${each.key}-${var.workload}-${var.environment}"
  target_resource_id         = each.value
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}
