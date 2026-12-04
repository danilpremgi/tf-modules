# The settings you can pass into the module.

variable "name" {
  description = "APIM name, e.g. apim-contoso-dev-uks-001. Must be unique across Azure and can't be changed later."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{0,48}[a-zA-Z0-9]$", var.name))
    error_message = "name must be 2 to 50 letters, numbers and hyphens, starting with a letter and not ending with a hyphen."
  }
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "uksouth"
}

variable "resource_group_name" {
  description = "Resource group for APIM and its Application Insights."
  type        = string
}

variable "create_resource_group" {
  description = "false uses a resource group that already exists."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags for new resources."
  type        = map(string)
}

variable "sku_name" {
  description = "Tier and size. Developer_1 for non-prod (no SLA), Premium_1 or more for Prod."
  type        = string
  default     = "Developer_1"

  validation {
    condition     = can(regex("^(Developer_1|Premium_[1-9][0-9]*)$", var.sku_name))
    error_message = "sku_name must be Developer_1 or Premium_<units>. Other tiers can't run privately inside a VNet in this way."
  }
}

variable "publisher_name" {
  description = "Organisation name shown by APIM."
  type        = string
}

variable "publisher_email" {
  description = "Where APIM sends its notifications."
  type        = string
}

variable "subnet_id" {
  description = "Subnet for APIM only. It needs an NSG with APIM's rules (README, Section 2)."
  type        = string
}

variable "log_analytics_workspace_id" {
  description = "Existing Log Analytics workspace for APIM's logs and Application Insights."
  type        = string
}

variable "application_insights_name" {
  description = "Application Insights for APIM. The AI APIs send their token metrics here."
  type        = string
}

variable "custom_domain" {
  description = <<-EOT
    Your own hostname for APIM. Null uses <name>.azure-api.net.
      host_name                 e.g. ai-gateway.example.com
      key_vault_certificate_id  the certificate's Key Vault secret URL, without a version, so renewals are picked up
      key_vault_id              the Key Vault's resource ID. APIM gets Key Vault Secrets User on it
  EOT
  type = object({
    host_name                = string
    key_vault_certificate_id = string
    key_vault_id             = string
  })
  default = null
}
