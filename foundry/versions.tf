# The Terraform and provider versions the module needs.

# azapi is only for what azurerm below 4.60 can't do: Foundry connections and capability hosts.
terraform {
  required_version = ">= 1.10.5"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.55, < 4.60" # 4.55 is the first with Foundry projects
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
