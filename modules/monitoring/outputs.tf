output "alert_count" {
  value = length(azurerm_monitor_activity_log_alert.watch)
}

output "flow_log_id" {
  value = azurerm_network_watcher_flow_log.vnet.id
}
