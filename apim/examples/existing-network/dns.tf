# Optional DNS, so APIM's default name resolves inside the VNet.

# Only covers this APIM. Never create a zone for azure-api.net itself: it breaks other services.
resource "azurerm_private_dns_zone" "apim" {
  count = var.create_private_dns ? 1 : 0

  name                = "${var.name}.azure-api.net"
  resource_group_name = module.apim.resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_a_record" "apim" {
  count = var.create_private_dns ? 1 : 0

  name                = "@"
  zone_name           = azurerm_private_dns_zone.apim[0].name
  resource_group_name = module.apim.resource_group_name
  ttl                 = 300
  records             = module.apim.private_ip_addresses
}

resource "azurerm_private_dns_zone_virtual_network_link" "apim" {
  count = var.create_private_dns ? 1 : 0

  name                  = "link-${var.network.vnet}"
  private_dns_zone_name = azurerm_private_dns_zone.apim[0].name
  resource_group_name   = module.apim.resource_group_name
  virtual_network_id    = data.azurerm_virtual_network.vnet.id
}
