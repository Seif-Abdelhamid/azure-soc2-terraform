variable "location" {
  description = "Azure region for every resource in the lab."
  type        = string
  default     = "northcentralus"
}

variable "prefix" {
  description = "Short name used in every resource name."
  type        = string
  default     = "soc2lab"

  validation {
    condition     = can(regex("^[a-z0-9]{3,10}$", var.prefix))
    error_message = "prefix must be 3-10 lowercase letters or digits (it is reused in the storage account name)."
  }
}

variable "vm_size" {
  description = "VM size. Standard_B2ats_v2 (2 vCPU, 1 GiB) is the cheapest B-series size with capacity in the allowed region."
  type        = string
  default     = "Standard_B2ats_v2"
}

variable "admin_username" {
  description = "Local admin user on the VM (SSH key only; password login is disabled)."
  type        = string
  default     = "azureops"
}

variable "allowed_storage_ip" {
  description = "Public IP (CIDR or bare address) allowed through the storage account firewall so Terraform can manage containers. Leave empty to allow only the lab subnet."
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Days to keep blobs in the log container before lifecycle deletion."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default = {
    project    = "azure-soc2-terraform"
    managed_by = "terraform"
    purpose    = "soc2-readiness-lab"
  }
}

variable "ssh_public_key_path" {
  description = "Path to the OpenSSH public key for the VM admin user."
  type        = string
  default     = "~/.ssh/soc2lab_ed25519.pub"
}

variable "alert_email" {
  description = "Optional e-mail for security alerts (kept out of the repo; pass with -var or TF_VAR_alert_email)."
  type        = string
  default     = ""
}

variable "operator_ip" {
  description = "Your public IP, allowed through the Key Vault firewall so Terraform can create keys (e.g. $(curl -s https://api.ipify.org))."
  type        = string
  default     = ""
}
