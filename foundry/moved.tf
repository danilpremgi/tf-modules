# v1.2.0 renamed resources from "this" and ad hoc names to the Azure resource abbreviations their
# Azure names use. These blocks tell Terraform each old name and new name are the same resource,
# so a caller upgrading from v1.0.0 or v1.1.0 gets a plan with no changes instead of every
# resource being destroyed and recreated. Keep them for as long as anyone might upgrade from
# v1.1.0 or earlier.

moved {
  from = azurerm_resource_group.ai
  to   = azurerm_resource_group.rg
}

moved {
  from = azurerm_cosmosdb_account.this
  to   = azurerm_cosmosdb_account.cosno
}

moved {
  from = azurerm_storage_account.this
  to   = azurerm_storage_account.st
}

moved {
  from = azurerm_search_service.this
  to   = azurerm_search_service.srch
}

moved {
  from = azurerm_key_vault.this
  to   = azurerm_key_vault.kv
}

moved {
  from = azurerm_private_endpoint.this
  to   = azurerm_private_endpoint.pep
}

moved {
  from = azurerm_monitor_diagnostic_setting.this
  to   = azurerm_monitor_diagnostic_setting.diag
}

moved {
  from = azurerm_cognitive_account.foundry
  to   = azurerm_cognitive_account.aif
}

moved {
  from = azurerm_cognitive_account_project.this
  to   = azurerm_cognitive_account_project.proj
}

moved {
  from = azurerm_cognitive_account_rai_policy.guardrail
  to   = azurerm_cognitive_account_rai_policy.raip
}

moved {
  from = azurerm_cognitive_deployment.this
  to   = azurerm_cognitive_deployment.model
}

# Added in v1.1.0, so only callers on v1.1.0 have it under the old name.
moved {
  from = azurerm_application_insights.this
  to   = azurerm_application_insights.appi
}
