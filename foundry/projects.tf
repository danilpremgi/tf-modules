# Stages 3 and 4: the projects and what each one can access.

locals {
  projects = local.stage_projects ? var.projects : {}

  # Roles for each project's identity.
  project_roles = merge([
    for p in keys(local.projects) : {
      "${p}|foundry_user"        = { project = p, scope = azurerm_cognitive_account.aif[0].id, role = "foundry_user" }
      "${p}|cosmos_operator"     = { project = p, scope = local.cosmos.id, role = "cosmos_db_operator" }
      "${p}|storage_contributor" = { project = p, scope = local.storage.id, role = "storage_account_contributor" }
      "${p}|blob_contributor"    = { project = p, scope = local.storage.id, role = "storage_blob_data_contributor" }
      "${p}|search_index_data"   = { project = p, scope = local.search.id, role = "search_index_data_contributor" }
      "${p}|search_service"      = { project = p, scope = local.search.id, role = "search_service_contributor" }
    }
  ]...)

  project_internal_ids = {
    for p, d in data.azapi_resource.project : p => d.output.properties.internalId
  }
  # The internal ID with dashes added, as used in the project's storage container names.
  workspace_ids = {
    for p, id in local.project_internal_ids : p => join("-", [
      substr(id, 0, 8), substr(id, 8, 4), substr(id, 12, 4), substr(id, 16, 4), substr(id, 20, 12),
    ])
  }
}

resource "azurerm_cognitive_account_project" "proj" {
  for_each = local.projects

  name                 = each.key
  cognitive_account_id = azurerm_cognitive_account.aif[0].id
  location             = var.location
  display_name         = coalesce(each.value.display_name, each.key)
  description          = each.value.description == "" ? null : each.value.description # azurerm rejects an empty string
  tags                 = var.tags

  identity {
    type = "SystemAssigned"
  }

  depends_on = [azapi_resource.kv_connection]
}

# Wait for the new identity to exist before giving it roles.
resource "time_sleep" "project_identity" {
  for_each = local.projects

  create_duration = "10s"
  depends_on      = [azurerm_cognitive_account_project.proj]
}

resource "azurerm_role_assignment" "project" {
  for_each = local.project_roles

  scope                            = each.value.scope
  role_definition_id               = local.role_def[each.value.role]
  principal_id                     = azurerm_cognitive_account_project.proj[each.value.project].identity[0].principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true

  depends_on = [time_sleep.project_identity]
}

# Wait for the roles to apply before turning on agents.
resource "time_sleep" "project_roles" {
  for_each = local.projects

  create_duration = var.role_propagation_wait
  depends_on      = [azurerm_role_assignment.project]
}

locals {
  # Stage 4 roles are for things the capability host creates in stage 3.
  post_cap_projects = local.stage_post_cap ? local.projects : {}
}

resource "azurerm_cosmosdb_sql_role_assignment" "project_enterprise_memory" {
  for_each = local.post_cap_projects

  name                = uuidv5("url", "${local.cosmos.id}|${azurerm_cognitive_account_project.proj[each.key].identity[0].principal_id}|enterprise_memory")
  resource_group_name = local.cosmos.resource_group
  account_name        = local.cosmos.name
  role_definition_id  = "${local.cosmos.id}/sqlRoleDefinitions/${local.cosmos_data_contributor}"
  principal_id        = azurerm_cognitive_account_project.proj[each.key].identity[0].principal_id
  scope               = "${local.cosmos.id}/dbs/enterprise_memory"

  depends_on = [azapi_resource.project_capability_host]
}

# The condition only limits blob tags. It doesn't keep projects' files apart.
resource "azurerm_role_assignment" "project_agent_containers" {
  for_each = local.post_cap_projects

  scope                            = local.storage.id
  role_definition_id               = local.role_def.storage_blob_data_owner
  principal_id                     = azurerm_cognitive_account_project.proj[each.key].identity[0].principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
  condition_version                = "2.0"
  condition                        = <<-EOT
  (
    (
      !(ActionMatches{'Microsoft.Storage/storageAccounts/blobServices/containers/blobs/tags/read'})
      AND  !(ActionMatches{'Microsoft.Storage/storageAccounts/blobServices/containers/blobs/filter/action'})
      AND  !(ActionMatches{'Microsoft.Storage/storageAccounts/blobServices/containers/blobs/tags/write'})
    )
    OR
    (@Resource[Microsoft.Storage/storageAccounts/blobServices/containers:name] StringStartsWithIgnoreCase '${local.workspace_ids[each.key]}'
    AND @Resource[Microsoft.Storage/storageAccounts/blobServices/containers:name] StringLikeIgnoreCase '*-azureml-agent')
  )
  EOT

  depends_on = [azapi_resource.project_capability_host]
}

# Lets APIM call the project's agents. Only if published_by_apim is true.
resource "azurerm_role_assignment" "apim_agent_consumer" {
  for_each = var.apim_principal_id == null ? {} : { for p, v in local.projects : p => v if v.published_by_apim }

  scope                            = azurerm_cognitive_account_project.proj[each.key].id
  role_definition_id               = local.role_def.foundry_agent_consumer
  principal_id                     = local.apim_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}
