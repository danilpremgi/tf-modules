# Values for other code to use, such as the APIM and firewall setup.

output "foundry_account_id" {
  value = try(azurerm_cognitive_account.aif[0].id, null)
}

output "foundry_principal_id" {
  value = try(azurerm_cognitive_account.aif[0].identity[0].principal_id, null)
}

output "private_endpoint_ips" {
  description = "Private IPs, for the hub firewall rules and NSGs."
  value       = { for k, p in azurerm_private_endpoint.pep : k => p.private_service_connection[0].private_ip_address }
}

output "project_principal_ids" {
  description = "Project identities. Each goes in the APIM identity tfvars (Models.Invoke) and the scope tfvars allowlists."
  value       = { for p, r in azurerm_cognitive_account_project.proj : p => r.identity[0].principal_id }
}

output "project_workspace_ids" {
  value = local.workspace_ids
}

output "foundry_account_name" {
  value = try(azurerm_cognitive_account.aif[0].name, null)
}

output "foundry_endpoint" {
  description = "The account's endpoint. APIM's models API backend."
  value       = try(azurerm_cognitive_account.aif[0].endpoint, null)
}

output "resource_group_id" {
  value = local.rg.id
}

output "project_ids" {
  value = { for p, r in azurerm_cognitive_account_project.proj : p => r.id }
}

output "data_store_ids" {
  value = {
    cosmos    = local.cosmos.id
    storage   = local.storage.id
    search    = local.search.id
    key_vault = local.key_vault.id
  }
}

output "application_insights_ids" {
  description = "(v1.1.0) Application Insights per use case."
  value       = { for k, a in azurerm_application_insights.appi : k => a.id }
}

output "application_insights_connection_strings" {
  description = "(v1.1.0) For apps that send their own traces to the use case's Application Insights."
  value       = { for k, a in azurerm_application_insights.appi : k => a.connection_string }
  sensitive   = true
}

output "foundry_private_endpoint_ips" {
  description = "The three static IPs of the Foundry account's private endpoint. NSG and firewall rules must allow all of them."
  value       = values(local.foundry_private_endpoint_ips)
}
