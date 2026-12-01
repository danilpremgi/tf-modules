# Build stage 2: the Foundry resource with every (fixed)
# setting on the first apply, its private endpoint (data_stores.tf), the Foundry identity's Key
# Vault role and the Key Vault connection (connections.tf).
#
# HARD GATES before raising build_stage to 2:
#   - the hub firewall rules for the agent subnet are in place, or agent provisioning fails
#   - every stage 1 private endpoint resolves to a private IP
#
# Account capability host: with network injection, Agent Service creates it, bound to the agent
# subnet, so it is NOT created here.

resource "azurerm_cognitive_account" "foundry" {
  count = local.stage_account ? 1 : 0

  name                = var.names.foundry_account
  location            = var.location
  resource_group_name = local.rg.name
  kind                = "AIServices"
  sku_name            = "S0"
  tags                = var.tags

  custom_subdomain_name         = var.names.foundry_account # (fixed)
  project_management_enabled    = true                      # (fixed)
  local_auth_enabled            = false                     # Entra ID only
  public_network_access_enabled = false

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }

  # Standard agent setup in the landing zone's agent subnet (fixed)
  network_injection {
    scenario  = "agent"
    subnet_id = var.agent_subnet_id
  }

  identity {
    type = "SystemAssigned"
  }

  lifecycle {
    prevent_destroy = true # The plan must never replace the Foundry resource
  }
}

# Microsoft's minimum role for the Key Vault connection. Can take up to 30 minutes to apply.
resource "azurerm_role_assignment" "foundry_kv_secrets_officer" {
  count = local.stage_account ? 1 : 0

  scope                            = local.key_vault.id
  role_definition_id               = local.role_def.key_vault_secrets_officer
  principal_id                     = azurerm_cognitive_account.foundry[0].identity[0].principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "time_sleep" "foundry_kv_role" {
  count = local.stage_account ? 1 : 0

  create_duration = "300s"
  depends_on      = [azurerm_role_assignment.foundry_kv_secrets_officer]
}

# APIM's model calls: Foundry User on the Foundry account.
resource "azurerm_role_assignment" "apim_foundry_user" {
  count = local.stage_account && var.apim_principal_id != null ? 1 : 0

  scope                            = azurerm_cognitive_account.foundry[0].id
  role_definition_id               = local.role_def.foundry_user
  principal_id                     = local.apim_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}
