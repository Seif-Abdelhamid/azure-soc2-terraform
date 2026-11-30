# Storage account for logs: HTTPS/TLS 1.2 only, no public blob access, no shared keys
# (Entra ID auth only), firewall closed except the lab subnet and trusted Azure services,
# versioning + soft delete, and a lifecycle rule that expires old logs.

resource "azurerm_storage_account" "logs" {
  name                              = var.name
  location                          = var.location
  resource_group_name               = var.resource_group_name
  account_kind                      = "StorageV2"
  account_tier                      = "Standard"
  account_replication_type          = "LRS"
  https_traffic_only_enabled        = true
  min_tls_version                   = "TLS1_2"
  allow_nested_items_to_be_public   = false
  shared_access_key_enabled         = false
  default_to_oauth_authentication   = true
  infrastructure_encryption_enabled = true
  public_network_access_enabled     = true # reachable only through the network rules below
  tags                              = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.cmk_identity_id]
  }

  # Encrypt with our own Key Vault key (versionless ID = follows automatic rotation).
  customer_managed_key {
    key_vault_key_id          = var.cmk_key_id
    user_assigned_identity_id = var.cmk_identity_id
  }

  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = 7
    }

    container_delete_retention_policy {
      days = 7
    }
  }

  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices", "Logging", "Metrics"]
    virtual_network_subnet_ids = [var.subnet_id]
    ip_rules                   = var.allowed_ip == "" ? [] : [var.allowed_ip]
  }
}

# Created through Azure Resource Manager (storage_account_id), so Terraform never
# needs data-plane access through the storage firewall.
resource "azurerm_storage_container" "logs" {
  name                  = "logs"
  storage_account_id    = azurerm_storage_account.logs.id
  container_access_type = "private"
}

resource "azurerm_storage_management_policy" "expire_logs" {
  storage_account_id = azurerm_storage_account.logs.id

  rule {
    name    = "expire-old-logs"
    enabled = true

    filters {
      prefix_match = ["logs/"]
      blob_types   = ["blockBlob"]
    }

    actions {
      base_blob {
        delete_after_days_since_modification_greater_than = var.retention_days
      }
      version {
        delete_after_days_since_creation = var.retention_days
      }
    }
  }

  # Enabling the VNet flow log (modules/monitoring) makes Azure add its own
  # "flowLogRetentionPolicy_<timestamp>" rule to this policy to enforce the 90-day
  # flow-log retention. Ignore rule changes so Terraform doesn't delete Azure's rule.
  lifecycle {
    ignore_changes = [rule]
  }
}

# Least privilege: the VM identity can read/write blobs in this one account only.
resource "azurerm_role_assignment" "vm_writes_logs" {
  scope                = azurerm_storage_account.logs.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = var.writer_principal_id
  principal_type       = "ServicePrincipal"
}

# Private endpoint: the VNet reaches blob storage over a private IP in the lab subnet,
# resolved through a private DNS zone linked to the VNet.
resource "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "blob" {
  name                  = "link-${var.name}"
  resource_group_name   = var.resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.blob.name
  virtual_network_id    = var.vnet_id
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "blob" {
  name                = "pe-${var.name}-blob"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "blob"
    private_connection_resource_id = azurerm_storage_account.logs.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "blob"
    private_dns_zone_ids = [azurerm_private_dns_zone.blob.id]
  }
}
