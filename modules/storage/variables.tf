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
  description = "Subnet allowed through the storage firewall (service endpoint)."
  type        = string
}

variable "allowed_ip" {
  description = "Optional extra public IP allowed through the firewall."
  type        = string
  default     = ""
}

variable "retention_days" {
  type = number
}

variable "writer_principal_id" {
  description = "Principal (managed identity) granted Storage Blob Data Contributor."
  type        = string
}

variable "tags" {
  type = map(string)
}
