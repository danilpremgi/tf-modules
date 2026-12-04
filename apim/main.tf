# The APIM instance, its logging and its optional hostname. The AI APIs are deployed separately.

resource "azurerm_resource_group" "rg" {
  count = var.create_resource_group ? 1 : 0

  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}

locals {
  # Waits for the resource group when the module creates it.
  resource_group_name = var.create_resource_group ? azurerm_resource_group.rg[0].name : var.resource_group_name
}

# Takes 30 minutes to over an hour to create.
resource "azurerm_api_management" "apim" {
  name                          = var.name
  location                      = var.location
  resource_group_name           = local.resource_group_name
  sku_name                      = var.sku_name
  publisher_name                = var.publisher_name
  publisher_email               = var.publisher_email
  virtual_network_type          = "Internal" # Only reachable from your network
  public_network_access_enabled = true       # Azure requires this to create it. Callers still can't reach it from the internet
  tags                          = var.tags

  virtual_network_configuration {
    subnet_id = var.subnet_id
  }

  # Foundry trusts this identity, so APIM needs no keys.
  identity {
    type = "SystemAssigned"
  }

  lifecycle {
    ignore_changes = [tags] # Azure Policy can add tags, and each APIM update is slow
  }
}

# Logs and metrics

resource "azurerm_monitor_diagnostic_setting" "diag" {
  name                           = "diag-${var.name}"
  target_resource_id             = azurerm_api_management.apim.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category_group = "allLogs"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}

resource "azurerm_application_insights" "appi" {
  name                = var.application_insights_name
  location            = var.location
  resource_group_name = local.resource_group_name
  workspace_id        = var.log_analytics_workspace_id
  application_type    = "other"
  tags                = var.tags
}

# The AI APIs use this to send metrics to Application Insights.
resource "azurerm_api_management_logger" "appi" {
  name                = var.application_insights_name
  api_management_name = azurerm_api_management.apim.name
  resource_group_name = local.resource_group_name
  resource_id         = azurerm_application_insights.appi.id

  application_insights {
    connection_string = azurerm_application_insights.appi.connection_string
  }
}

# Your own hostname (optional)

resource "azurerm_role_assignment" "key_vault" {
  count = var.custom_domain == null ? 0 : 1

  scope                            = var.custom_domain.key_vault_id
  role_definition_name             = "Key Vault Secrets User"
  principal_id                     = azurerm_api_management.apim.identity[0].principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# Gives the role time to apply before APIM reads the certificate.
resource "time_sleep" "key_vault_role" {
  count = var.custom_domain == null ? 0 : 1

  create_duration = "300s"
  depends_on      = [azurerm_role_assignment.key_vault]
}

resource "azurerm_api_management_custom_domain" "gateway" {
  count = var.custom_domain == null ? 0 : 1

  api_management_id = azurerm_api_management.apim.id

  gateway {
    host_name                = var.custom_domain.host_name
    key_vault_certificate_id = var.custom_domain.key_vault_certificate_id
    default_ssl_binding      = true
  }

  depends_on = [time_sleep.key_vault_role]
}
