variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "subscription_id" {
  description = "Full subscription resource ID (/subscriptions/...) the alerts watch."
  type        = string
}

variable "vnet_id" {
  type = string
}

variable "storage_account_id" {
  type = string
}

variable "alert_email" {
  description = "Optional address for alert e-mails. Empty = alerts are recorded in Azure Monitor only."
  type        = string
  default     = ""
}

variable "tags" {
  type = map(string)
}
