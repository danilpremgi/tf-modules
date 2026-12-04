# Values for other code to use, such as the Foundry module and the AI APIs.

output "id" {
  description = "APIM's resource ID."
  value       = azurerm_api_management.apim.id
}

output "name" {
  description = "APIM's name."
  value       = azurerm_api_management.apim.name
}

output "resource_group_name" {
  description = "APIM's resource group."
  value       = local.resource_group_name
}

output "principal_id" {
  description = "APIM's identity. Pass it to the Foundry module as apim_principal_id."
  value       = azurerm_api_management.apim.identity[0].principal_id
}

output "private_ip_addresses" {
  description = "APIM's private IPs, for DNS records and firewall rules."
  value       = azurerm_api_management.apim.private_ip_addresses
}

output "hostname" {
  description = "The name callers use. Pass it to the Foundry module as ai_hostname."
  value       = var.custom_domain == null ? "${var.name}.azure-api.net" : var.custom_domain.host_name
}

output "logger_id" {
  description = "The Application Insights logger. The AI APIs need it as apim_logger_id."
  value       = azurerm_api_management_logger.appi.id
}
