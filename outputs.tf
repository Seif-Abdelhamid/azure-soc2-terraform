output "resource_group" {
  value = azurerm_resource_group.lab.name
}

output "vm_name" {
  value = module.compute.vm_name
}

output "vm_private_ip" {
  value = module.compute.private_ip
}

output "storage_account" {
  value = module.storage.account_name
}

output "managed_identity" {
  value = module.identity.name
}

output "vnet" {
  value = module.network.vnet_name
}
