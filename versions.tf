terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      # Lab teardown should remove everything inside the group.
      prevent_deletion_if_contains_resources = false
    }
  }
  # Subscription comes from `az login` / ARM_SUBSCRIPTION_ID; nothing is hard-coded.
  storage_use_azuread = true
}
