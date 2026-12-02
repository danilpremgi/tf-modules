# v1.1.0: per use case resources (build stage 3 and later).
#
#   - Application Insights, one per use case (var.application_insights), workspace-based in the
#     shared Log Analytics workspace, and a connection from each of the use case's projects to it,
#     so their agent traces go there.
#   - Extra role assignments on a single project (projects[*].role_assignments), for example the
#     use case's pipeline identity as Foundry User on its own projects only.

locals {
  application_insights = local.stage_projects ? var.application_insights : {}

  projects_with_app_insights = { for p, v in local.projects : p => v if v.application_insights != null }

  project_extra_roles = merge([
    for p, v in local.projects : {
      for k, r in v.role_assignments : "${p}|${k}" => merge(r, { project = p })
    }
  ]...)

  # A named role, or a role definition GUID.
  extra_role_definition = {
    for k, r in local.project_extra_roles :
    k => contains(keys(local.role_def), r.role) ? local.role_def[r.role] : "${local.sub_scope}/providers/Microsoft.Authorization/roleDefinitions/${r.role}"
  }
}

resource "azurerm_application_insights" "appi" {
  for_each = local.application_insights

  name                = each.value.name
  location            = var.location
  resource_group_name = local.rg.name
  workspace_id        = var.log_analytics_workspace_id
  application_type    = "other"
  retention_in_days   = each.value.retention_in_days
  tags                = var.tags
}

# The project's connection to its use case's Application Insights. Foundry's Application Insights
# connection uses the connection string as its credential, so it's sent with sensitive_body and
# never shown in plans. Confirm the category and authType on the first build against one created
# in the portal and read back with az rest.
resource "azapi_resource" "app_insights_connection" {
  for_each = local.projects_with_app_insights

  type      = "Microsoft.CognitiveServices/accounts/projects/connections@${local.connections_api}"
  name      = "appi-${each.value.application_insights}"
  parent_id = azurerm_cognitive_account_project.proj[each.key].id
  retry     = local.foundry_retry

  schema_validation_enabled = false # credentials are in sensitive_body

  body = {
    properties = {
      category = "AppInsights"
      target   = azurerm_application_insights.appi[each.value.application_insights].id
      authType = "ApiKey"
      metadata = {
        ApiType    = "Azure"
        ResourceId = azurerm_application_insights.appi[each.value.application_insights].id
      }
    }
  }

  sensitive_body = {
    properties = {
      credentials = {
        key = azurerm_application_insights.appi[each.value.application_insights].connection_string
      }
    }
  }

  # After the store connections and capability host, so they aren't created at the same time.
  depends_on = [azapi_resource.project_capability_host]
}

resource "azurerm_role_assignment" "project_extra" {
  for_each = local.project_extra_roles

  scope                            = azurerm_cognitive_account_project.proj[each.value.project].id
  role_definition_id               = local.extra_role_definition[each.key]
  principal_id                     = each.value.principal_id
  principal_type                   = each.value.principal_type
  description                      = each.value.description
  skip_service_principal_aad_check = each.value.principal_type == "ServicePrincipal"
}
