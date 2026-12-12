resource "azurerm_resource_group" "this" {
  name     = local.name
  location = local.location_key
  tags     = local.tags

  lifecycle {
    precondition {
      condition     = local.short_code != ""
      error_message = "No short code is known for location '${var.location}'. Add it to region_codes in the module, or set short_code."
    }

    precondition {
      condition     = length(local.name) <= 90
      error_message = "Resource group names can be at most 90 characters."
    }
  }
}

resource "azurerm_management_lock" "this" {
  count = var.enable_lock ? 1 : 0

  name       = "lock-${local.name}"
  scope      = azurerm_resource_group.this.id
  lock_level = "CanNotDelete"
  notes      = "Managed by Terraform. Remove the lock before deleting this resource group."
}