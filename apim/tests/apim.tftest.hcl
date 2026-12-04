# Runs against fake providers, so it needs no Azure access.

mock_provider "time" {}

mock_provider "azurerm" {
  mock_resource "azurerm_api_management" {
    defaults = {
      id                   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-apim/providers/Microsoft.ApiManagement/service/apim-test"
      private_ip_addresses = ["10.0.0.5"]
      identity             = { principal_id = "11111111-1111-1111-1111-111111111111", tenant_id = "22222222-2222-2222-2222-222222222222" }
    }
  }
  mock_resource "azurerm_application_insights" {
    defaults = {
      id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-apim/providers/Microsoft.Insights/components/appi-apim-test"
      connection_string = "InstrumentationKey=00000000-0000-0000-0000-000000000000"
    }
  }
}

variables {
  name                       = "apim-test"
  resource_group_name        = "rg-apim"
  tags                       = {}
  publisher_name             = "Test"
  publisher_email            = "test@example.com"
  subnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-net/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-apim"
  log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-log/providers/Microsoft.OperationalInsights/workspaces/log"
  application_insights_name  = "appi-apim-test"
}

run "private_by_default" {
  assert {
    condition     = azurerm_api_management.apim.virtual_network_type == "Internal"
    error_message = "APIM must be private."
  }
  assert {
    condition     = output.principal_id == "11111111-1111-1111-1111-111111111111" && output.hostname == "apim-test.azure-api.net"
    error_message = "The outputs the Foundry module needs are wrong."
  }
  assert {
    condition     = length(azurerm_api_management_custom_domain.gateway) == 0 && length(azurerm_role_assignment.key_vault) == 0
    error_message = "No hostname or Key Vault role should be created by default."
  }
}

run "custom_domain" {
  variables {
    custom_domain = {
      host_name                = "ai-gateway.example.com"
      key_vault_certificate_id = "https://kv-test.vault.azure.net/secrets/ai-gateway"
      key_vault_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-kv/providers/Microsoft.KeyVault/vaults/kv-test"
    }
  }
  assert {
    condition     = output.hostname == "ai-gateway.example.com" && length(azurerm_api_management_custom_domain.gateway) == 1
    error_message = "The custom hostname should be used."
  }
}

run "existing_resource_group" {
  command = plan
  variables {
    create_resource_group = false
  }
  assert {
    condition     = length(azurerm_resource_group.rg) == 0
    error_message = "An existing resource group must not be created."
  }
}

run "rejects_unsupported_tier" {
  command = plan
  variables {
    sku_name = "Consumption_0"
  }
  expect_failures = [var.sku_name]
}
