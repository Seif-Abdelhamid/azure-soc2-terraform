output "key_vault_id" {
  value = azurerm_key_vault.this.id
}

output "storage_key_id" {
  value      = azurerm_key_vault_key.cmk["storage"].versionless_id
  depends_on = [time_sleep.encryption_roles]
}

output "storage_cmk_identity_id" {
  value = azurerm_user_assigned_identity.storage_cmk.id
}

# Depending on this output makes consumers wait until the encryption identities
# can actually use the vault.
output "disk_encryption_set_id" {
  value      = azurerm_disk_encryption_set.vm.id
  depends_on = [time_sleep.encryption_roles]
}

output "ready" {
  value      = true
  depends_on = [time_sleep.encryption_roles]
}
