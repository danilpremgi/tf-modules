# Values shown after a deployment.

output "apim_principal_id" {
  description = "Goes in the Foundry module's apim_principal_id."
  value       = module.apim.principal_id
}

output "apim_hostname" {
  description = "Goes in the Foundry module's ai_hostname."
  value       = module.apim.hostname
}

output "apim_private_ip_addresses" {
  value = module.apim.private_ip_addresses
}

output "apim_logger_id" {
  description = "Goes in the AI APIs' apim_logger_id."
  value       = module.apim.logger_id
}
