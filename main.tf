resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

locals {
  name    = "${var.prefix}-${random_string.suffix.result}"
  st_name = "${var.prefix}${random_string.suffix.result}logs" # storage names: 3-24 lowercase alphanumerics
}

resource "azurerm_resource_group" "lab" {
  name     = "rg-${local.name}"
  location = var.location
  tags     = var.tags
}

module "network" {
  source              = "./modules/network"
  name                = local.name
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = var.tags
}

module "identity" {
  source              = "./modules/identity"
  name                = local.name
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = var.tags
}

module "security" {
  source              = "./modules/security"
  name                = local.name
  vault_name          = "kv-${var.prefix}-${random_string.suffix.result}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  operator_ip         = var.operator_ip
  tags                = var.tags
}

module "storage" {
  source              = "./modules/storage"
  name                = local.st_name
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  subnet_id           = module.network.private_subnet_id
  allowed_ip          = var.allowed_storage_ip
  retention_days      = var.log_retention_days
  writer_principal_id = module.identity.principal_id
  cmk_key_id          = module.security.storage_key_id
  cmk_identity_id     = module.security.storage_cmk_identity_id
  vnet_id             = module.network.vnet_id
  tags                = var.tags
}

module "compute" {
  source                 = "./modules/compute"
  name                   = local.name
  location               = azurerm_resource_group.lab.location
  resource_group_name    = azurerm_resource_group.lab.name
  subnet_id              = module.network.private_subnet_id
  vm_size                = var.vm_size
  admin_username         = var.admin_username
  identity_id            = module.identity.id
  ssh_public_key         = file(pathexpand(var.ssh_public_key_path))
  disk_encryption_set_id = module.security.disk_encryption_set_id
  tags                   = var.tags
}

# Export the subscription Activity Log (who changed what, when) to the log storage
# account. Removed again by `terraform destroy`.
data "azurerm_subscription" "current" {}

resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  name               = "diag-${local.name}-activity"
  target_resource_id = data.azurerm_subscription.current.id
  storage_account_id = module.storage.account_id

  enabled_log {
    category = "Administrative"
  }
  enabled_log {
    category = "Security"
  }
  enabled_log {
    category = "Policy"
  }
  enabled_log {
    category = "Alert"
  }
}

module "monitoring" {
  source              = "./modules/monitoring"
  name                = local.name
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  subscription_id     = data.azurerm_subscription.current.id
  vnet_id             = module.network.vnet_id
  storage_account_id  = module.storage.account_id
  alert_email         = var.alert_email
  tags                = var.tags
}

# Key Vault audit events (who used or changed keys) go to the log storage account.
resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  name               = "diag-${local.name}-kv"
  target_resource_id = module.security.key_vault_id
  storage_account_id = module.storage.account_id

  enabled_log {
    category = "AuditEvent"
  }
}
