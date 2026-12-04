# Runs against fake providers, so it needs no Azure access.

mock_provider "time" {}

mock_provider "azurerm" {
  mock_data "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-net/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-apim" }
  }
  mock_data "azurerm_virtual_network" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-net/providers/Microsoft.Network/virtualNetworks/vnet" }
  }
  mock_data "azurerm_log_analytics_workspace" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-log/providers/Microsoft.OperationalInsights/workspaces/log" }
  }
}

variables {
  name                      = "apim-test"
  resource_group_name       = "rg-apim"
  application_insights_name = "appi-apim-test"
  publisher_name            = "Test"
  publisher_email           = "test@example.com"
  tags                      = {}
  network                   = { resource_group = "rg-net", vnet = "vnet", subnet = "snet-apim" }
  log_analytics             = { name = "log", resource_group = "rg-log" }
}

run "no_dns_by_default" {
  command = plan
  assert {
    condition     = length(azurerm_private_dns_zone.apim) == 0
    error_message = "DNS should only be created when asked for."
  }
}

run "dns_covers_only_this_apim" {
  command = plan
  variables {
    create_private_dns = true
  }
  assert {
    condition     = azurerm_private_dns_zone.apim[0].name == "apim-test.azure-api.net"
    error_message = "The zone must never be azure-api.net itself."
  }
}
