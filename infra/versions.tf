terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.12"
    }
  }

  # Values come from backend.hcl, written by the prereq script
  backend "azurerm" {}
}

provider "azurerm" {
  features {}
}
