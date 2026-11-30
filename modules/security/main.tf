# Key management added after the second Prowler scan: a Key Vault holding
# customer-managed keys (CMK) for the log storage account and the VM's OS disk.
#
# - RBAC authorization (no access policies), purge protection, 7-day soft delete
# - Firewall default-deny; trusted Azure services + the operator IP only
# - RSA 3072 keys with an expiry and an automatic rotation policy
# - A dedicated identity for storage encryption; a Disk Encryption Set for the VM disk

data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "this" {
  name                          = var.vault_name
  location                      = var.location
  resource_group_name           = var.resource_group_name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  purge_protection_enabled      = true # required for CMK; the name stays reserved for 7 days after destroy
  soft_delete_retention_days    = 7
  public_network_access_enabled = true # reachable only through the network ACLs below
  tags                          = var.tags

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.operator_ip == "" ? [] : [var.operator_ip]
  }
}

# The operator (whoever runs Terraform) needs to create keys in the vault.
resource "azurerm_role_assignment" "operator_crypto_officer" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Crypto Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Azure RBAC takes a moment to propagate before the data-plane key calls work.
resource "time_sleep" "rbac_propagation" {
  depends_on      = [azurerm_role_assignment.operator_crypto_officer]
  create_duration = "60s"
}

resource "azurerm_key_vault_key" "cmk" {
  for_each        = toset(["storage", "disk"])
  name            = "cmk-${each.key}"
  key_vault_id    = azurerm_key_vault.this.id
  key_type        = "RSA"
  key_size        = 3072
  key_opts        = ["wrapKey", "unwrapKey"]
  expiration_date = timeadd(time_static.created.rfc3339, "8760h") # 1 year

  rotation_policy {
    automatic {
      time_before_expiry = "P30D"
    }
    expire_after         = "P365D"
    notify_before_expiry = "P29D"
  }

  depends_on = [time_sleep.rbac_propagation]

  lifecycle {
    ignore_changes = [expiration_date] # rotation moves the expiry; don't fight it
  }
}

resource "time_static" "created" {}

# Identity the storage account uses to wrap/unwrap its key.
resource "azurerm_user_assigned_identity" "storage_cmk" {
  name                = "id-${var.name}-storage-cmk"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_role_assignment" "storage_cmk" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_user_assigned_identity.storage_cmk.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_disk_encryption_set" "vm" {
  name                      = "des-${var.name}"
  location                  = var.location
  resource_group_name       = var.resource_group_name
  key_vault_key_id          = azurerm_key_vault_key.cmk["disk"].versionless_id
  auto_key_rotation_enabled = true
  tags                      = var.tags

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_role_assignment" "disk_cmk" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_disk_encryption_set.vm.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "time_sleep" "encryption_roles" {
  depends_on      = [azurerm_role_assignment.storage_cmk, azurerm_role_assignment.disk_cmk]
  create_duration = "60s"
}
