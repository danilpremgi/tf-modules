output "name" {
  description = "Resource group name, for example rg-prod-uks-001."
  value       = azurerm_resource_group.this.name
}

output "id" {
  description = "Resource group ID."
  value       = azurerm_resource_group.this.id
}

output "location" {
  description = "Resource group location."
  value       = azurerm_resource_group.this.location
}

output "short_code" {
  description = "Region code used in the name."
  value       = local.short_code
}