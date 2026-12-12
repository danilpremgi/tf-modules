locals {
  # Region codes follow the Cloud Adoption Framework abbreviations.
  # Add more rows as you use more regions, or pass short_code instead.
  region_codes = {
    uksouth            = "uks"
    ukwest             = "ukw"
    centralindia       = "inc"
    southindia         = "ins"
    westindia          = "inw"
    northeurope        = "eun"
    westeurope         = "euw"
    eastus             = "eus"
    eastus2            = "eus2"
    centralus          = "cus"
    westus2            = "wus2"
    southeastasia      = "sea"
    eastasia           = "ea"
    australiaeast      = "ae"
    canadacentral      = "cac"
    francecentral      = "frc"
    germanywestcentral = "gwc"
  }

  location_key = lower(replace(var.location, " ", ""))
  short_code   = var.short_code != null ? var.short_code : lookup(local.region_codes, local.location_key, "")

  # rg-<environment>-<region>-<instance>, or with a workload:
  # rg-<workload>-<environment>-<region>-<instance>
  name = join("-", compact(["rg", var.workload, var.environment, local.short_code, var.instance]))

  tags = merge(
    {
      environment = var.environment
      managed_by  = "terraform"
    },
    var.workload == "" ? {} : { workload = var.workload },
    var.tags
  )
}