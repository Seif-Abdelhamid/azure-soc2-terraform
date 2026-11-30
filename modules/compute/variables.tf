variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "vm_size" {
  type = string
}

variable "admin_username" {
  type = string
}

variable "ssh_public_key" {
  description = "OpenSSH public key for the admin user (the private key never enters Terraform state)."
  type        = string
}

variable "identity_id" {
  type = string
}

variable "tags" {
  type = map(string)
}

variable "disk_encryption_set_id" {
  description = "Disk Encryption Set (customer-managed key) for the OS disk."
  type        = string
}
