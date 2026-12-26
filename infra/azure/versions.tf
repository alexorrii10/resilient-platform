terraform {
  required_version = "~> 1.17"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.16" }
    random  = { source = "hashicorp/random", version = "~> 3.7" }
  }
  # Values come from bootstrap.sh: terraform init -backend-config=backend.hcl
  # Blob leases give the lock; use_azuread_auth avoids storage account keys.
  backend "azurerm" {
    container_name   = "tfstate"
    key              = "resilient-platform.tfstate"
    use_azuread_auth = true
  }
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false # `destroy` must leave nothing behind
    }
    key_vault {
      purge_soft_delete_on_destroy = true
    }
  }
  storage_use_azuread = true
}
