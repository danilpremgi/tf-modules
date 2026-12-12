variable "environment" {
  description = "Environment short name used in the resource group name, for example prod, nonprod, dev, test."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,10}$", var.environment))
    error_message = "environment must be 2 to 10 lowercase letters or digits, for example prod or dev."
  }
}

variable "location" {
  description = "Azure region, for example uksouth, ukwest or centralindia. Spaces and capitals are ignored."
  type        = string
}

variable "short_code" {
  description = "Optional override for the region code in the name. Leave null to use the built-in map."
  type        = string
  default     = null

  validation {
    condition     = var.short_code == null || can(regex("^[a-z0-9]{2,6}$", coalesce(var.short_code, "x")))
    error_message = "short_code must be 2 to 6 lowercase letters or digits."
  }
}

variable "workload" {
  description = "Optional workload or app name. When set, the name becomes rg-<workload>-<environment>-<region>-<instance>."
  type        = string
  default     = ""

  validation {
    condition     = var.workload == "" || can(regex("^[a-z0-9]{2,20}$", var.workload))
    error_message = "workload must be empty, or 2 to 20 lowercase letters or digits."
  }
}

variable "instance" {
  description = "Three-digit instance number."
  type        = string
  default     = "001"

  validation {
    condition     = can(regex("^[0-9]{3}$", var.instance))
    error_message = "instance must be exactly three digits, for example 001."
  }
}

variable "tags" {
  description = "Extra tags. These are merged over the standard tags, so you can override them."
  type        = map(string)
  default     = {}
}

variable "enable_lock" {
  description = "Add a CanNotDelete lock to the resource group."
  type        = bool
  default     = true
}

variable "regions" {
  type = map(object({
    index    = number
    location = string
    role     = string
  }))
}