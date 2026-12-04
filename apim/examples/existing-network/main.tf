# Looks up the existing network and logging, then calls the APIM module.

data "azurerm_virtual_network" "vnet" {
  name                = var.network.vnet
  resource_group_name = var.network.resource_group
}

data "azurerm_subnet" "snet_apim" {
  name                 = var.network.subnet
  virtual_network_name = var.network.vnet
  resource_group_name  = var.network.resource_group
}

data "azurerm_log_analytics_workspace" "log" {
  name                = var.log_analytics.name
  resource_group_name = var.log_analytics.resource_group
}

module "apim" {
  source = "../.."

  name                       = var.name
  resource_group_name        = var.resource_group_name
  application_insights_name  = var.application_insights_name
  publisher_name             = var.publisher_name
  publisher_email            = var.publisher_email
  tags                       = var.tags
  subnet_id                  = data.azurerm_subnet.snet_apim.id
  log_analytics_workspace_id = data.azurerm_log_analytics_workspace.log.id
}
