# foundry-platform v1.2.0: the Foundry platform module using azurerm wherever the pinned
# version supports it natively, and azapi ONLY for what azurerm can't do yet.
#
#   azurerm (native)                                  azapi (no azurerm resource below 4.60)
#   azurerm_cognitive_account, network_injection      Key Vault connection on the account
#   azurerm_cognitive_account_project (4.55.0+)       project connections to Cosmos DB, Storage, Search
#   azurerm_cognitive_account_rai_policy              project capability hosts
#   azurerm_cognitive_deployment                      APIM connection
#   data stores, private endpoints, roles             reading a project's internalId
#   Application Insights per use case (v1.1.0)        project connection to Application Insights (v1.1.0)
#
# When azurerm can be upgraded, move each azapi resource to azurerm as it gains support
# (connections from 4.81.0, capability hosts not yet), using moved/import blocks.
#
# azurerm 4.55.0 is the floor (first version with Foundry projects). Works with any azurerm pin
# that allows 4.55 or later and stays below 4.60, e.g. < 4.57 or < 4.58.

terraform {
  required_version = ">= 1.10.5"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.55, < 4.60"
    }
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.5"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
  }
}
