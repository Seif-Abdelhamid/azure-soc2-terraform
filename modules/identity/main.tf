# A user-assigned managed identity for the VM. The VM uses it to write logs to
# storage, so no storage keys or connection strings ever live on the machine.

resource "azurerm_user_assigned_identity" "vm" {
  name                = "id-${var.name}-vm"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}
