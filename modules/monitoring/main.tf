# Detection layer added after the first Prowler scan (see README, "Remediation").
#
# 1. Activity-log alerts: fire whenever someone changes a security-relevant control
#    anywhere in the subscription. Activity-log alerts are free.
# 2. VNet flow logs: record every allowed/denied flow in the lab VNet to the log
#    storage account, kept for 90 days. Uses the Network Watcher Azure creates per region.

locals {
  # operation name => short label
  watched_operations = {
    "Microsoft.Network/networkSecurityGroups/write"    = "nsg-create-update"
    "Microsoft.Network/networkSecurityGroups/delete"   = "nsg-delete"
    "Microsoft.Network/publicIPAddresses/write"        = "public-ip-create-update"
    "Microsoft.Network/publicIPAddresses/delete"       = "public-ip-delete"
    "Microsoft.Security/securitySolutions/write"       = "security-solution-create-update"
    "Microsoft.Security/securitySolutions/delete"      = "security-solution-delete"
    "Microsoft.Sql/servers/firewallRules/write"        = "sql-firewall-create-update"
    "Microsoft.Sql/servers/firewallRules/delete"       = "sql-firewall-delete"
    "Microsoft.Authorization/policyAssignments/write"  = "policy-assignment-create"
    "Microsoft.Authorization/policyAssignments/delete" = "policy-assignment-delete"
  }
}

resource "azurerm_monitor_action_group" "security" {
  count               = var.alert_email == "" ? 0 : 1
  name                = "ag-${var.name}-security"
  resource_group_name = var.resource_group_name
  short_name          = "secalerts"
  tags                = var.tags

  email_receiver {
    name          = "security-owner"
    email_address = var.alert_email
  }
}

resource "azurerm_monitor_activity_log_alert" "watch" {
  for_each            = local.watched_operations
  name                = "alert-${var.name}-${each.value}"
  resource_group_name = var.resource_group_name
  location            = "global"
  scopes              = [var.subscription_id]
  description         = "Fires on ${each.key} anywhere in the subscription."
  tags                = var.tags

  criteria {
    category       = "Administrative"
    operation_name = each.key
  }

  dynamic "action" {
    for_each = azurerm_monitor_action_group.security
    content {
      action_group_id = action.value.id
    }
  }
}

data "azurerm_network_watcher" "region" {
  name                = "NetworkWatcher_${var.location}"
  resource_group_name = "NetworkWatcherRG"
}

resource "azurerm_network_watcher_flow_log" "vnet" {
  name                 = "fl-${var.name}-vnet"
  network_watcher_name = data.azurerm_network_watcher.region.name
  resource_group_name  = data.azurerm_network_watcher.region.resource_group_name
  target_resource_id   = var.vnet_id
  storage_account_id   = var.storage_account_id
  enabled              = true
  version              = 2
  tags                 = var.tags

  retention_policy {
    enabled = true
    days    = 90
  }
}
