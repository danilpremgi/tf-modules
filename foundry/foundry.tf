# Stage 2: the Foundry account and its access to Key Vault.

# Agent Service creates the account capability host itself.
resource "azurerm_cognitive_account" "aif" {
  count = local.stage_account ? 1 : 0

  name                = var.names.foundry_account
  location            = var.location
  resource_group_name = local.rg.name
  kind                = "AIServices"
  sku_name            = "S0"
  tags                = var.tags

  custom_subdomain_name         = var.names.foundry_account
  project_management_enabled    = true
  local_auth_enabled            = false
  public_network_access_enabled = false

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }

  # Agents run in this subnet. It can't be changed later.
  network_injection {
    scenario  = "agent"
    subnet_id = var.agent_subnet_id
  }

  identity {
    type = "SystemAssigned"
  }

  lifecycle {}
}

# Lets Foundry keep its connections' secrets in Key Vault.
resource "azurerm_role_assignment" "foundry_kv_secrets_officer" {
  count = local.stage_account ? 1 : 0

  scope                            = local.key_vault.id
  role_definition_id               = local.role_def.key_vault_secrets_officer
  principal_id                     = azurerm_cognitive_account.aif[0].identity[0].principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# The role can take up to 30 minutes to apply.
resource "time_sleep" "foundry_kv_role" {
  count = local.stage_account ? 1 : 0

  create_duration = "300s"
  depends_on      = [azurerm_role_assignment.foundry_kv_secrets_officer]
}

# Lets APIM call Foundry. Only if apim_principal_id is set.
resource "azurerm_role_assignment" "apim_foundry_user" {
  count = local.stage_account && var.apim_principal_id != null ? 1 : 0

  scope                            = azurerm_cognitive_account.aif[0].id
  role_definition_id               = local.role_def.foundry_user
  principal_id                     = local.apim_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}
