# The settings this deployment accepts. Their values are in the tfvars file.

variable "name" {
  description = "APIM name."
  type        = string
}

variable "resource_group_name" {
  description = "New resource group for APIM."
  type        = string
}

variable "application_insights_name" {
  description = "New Application Insights for APIM."
  type        = string
}

variable "publisher_name" {
  type = string
}

variable "publisher_email" {
  type = string
}

variable "tags" {
  type = map(string)
}

variable "network" {
  description = "The existing VNet and the subnet set aside for APIM."
  type = object({
    resource_group = string
    vnet           = string
    subnet         = string
  })
}

variable "log_analytics" {
  description = "The existing Log Analytics workspace."
  type = object({
    name           = string
    resource_group = string
  })
}

variable "create_private_dns" {
  description = "true makes <name>.azure-api.net resolve inside the VNet. Use false if your DNS is managed elsewhere."
  type        = bool
  default     = false
}
