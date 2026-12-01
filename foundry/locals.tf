data "azurerm_client_config" "current" {}

locals {
  stage_account  = var.build_stage >= 2
  stage_projects = var.build_stage >= 3
  stage_post_cap = var.build_stage >= 4

  location_short = var.location_short
  sub_scope      = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  # Role definition IDs, not names: the Foundry roles have been renamed, so names aren't stable.
  roles = {
    foundry_user                  = "53ca6127-db72-4b80-b1b0-d745d6d5456d"
    foundry_agent_consumer        = "eed3b665-ab3a-47b6-8f48-c9382fb1dad6"
    cosmos_db_operator            = "230815da-be43-4aae-9cb4-875f7bd000aa"
    storage_account_contributor   = "17d1049b-9a84-46fb-8f53-869881c3d3ab"
    storage_blob_data_contributor = "ba92f5b4-2d11-453d-a403-e96b0029c9fe"
    storage_blob_data_owner       = "b7e6dc6d-f1e8-4753-8033-0f276bb0955b"
    search_index_data_contributor = "8ebe5a00-799e-43f5-93ac-243d3dce84a7"
    search_service_contributor    = "7ca78c08-252a-4471-8644-bb5ff32d4ba0"
    key_vault_secrets_officer     = "b86a8fe4-44ce-4948-aee5-eccb2c155cd7"
  }

  # Cosmos DB built-in data plane role
  cosmos_data_contributor = "00000000-0000-0000-0000-000000000002"

  role_def = { for k, v in local.roles : k => "${local.sub_scope}/providers/Microsoft.Authorization/roleDefinitions/${v}" }


  apim_principal_id = var.apim_principal_id

  # Zone-redundant storage when var.zone_redundant (Prod).
  storage_replication = var.zone_redundant ? "ZRS" : "LRS"
}
