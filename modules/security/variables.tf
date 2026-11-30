variable "name" {
  type = string
}

variable "vault_name" {
  description = "Key Vault name (3-24 chars, globally unique)."
  type        = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "operator_ip" {
  description = "Public IP allowed through the vault firewall so Terraform can manage keys."
  type        = string
  default     = ""
}

variable "tags" {
  type = map(string)
}
