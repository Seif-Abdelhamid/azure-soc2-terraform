# One small Linux VM on the private subnet: no public IP, SSH keys only,
# Trusted Launch (Secure Boot + vTPM), platform-managed patching, and the
# user-assigned managed identity for storage access.

resource "azurerm_network_interface" "vm" {
  name                = "nic-${var.name}-vm"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
    # No public_ip_address_id: the VM is not reachable from the internet.
  }
}

resource "azurerm_linux_virtual_machine" "vm" {
  name                            = "vm-${var.name}"
  location                        = var.location
  resource_group_name             = var.resource_group_name
  size                            = var.vm_size
  admin_username                  = var.admin_username
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.vm.id]
  secure_boot_enabled             = true
  vtpm_enabled                    = true
  patch_mode                      = "AutomaticByPlatform"
  patch_assessment_mode           = "AutomaticByPlatform"
  provision_vm_agent              = true
  tags                            = var.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    name                   = "osdisk-${var.name}-vm"
    caching                = "ReadWrite"
    storage_account_type   = "Standard_LRS"
    disk_size_gb           = 30
    disk_encryption_set_id = var.disk_encryption_set_id # customer-managed key
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [var.identity_id]
  }

  boot_diagnostics {} # managed boot diagnostics storage (no extra account needed)
}
