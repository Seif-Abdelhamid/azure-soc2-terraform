output "vnet_name" {
  value = azurerm_virtual_network.this.name
}

output "private_subnet_id" {
  value = azurerm_subnet.private.id
}

output "nsg_id" {
  value = azurerm_network_security_group.private.id
}

output "vnet_id" {
  value = azurerm_virtual_network.this.id
}
