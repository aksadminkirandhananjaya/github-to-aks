data "azurerm_client_config" "me" {}

locals {
  namespace = "web"
  tags = {
    env        = "demo"
    owner      = "vcloudbitsbytes"
    app        = "orchard"
    costCenter = "lab"
    managedBy  = "terraform"
  }
}

resource "azurerm_resource_group" "main" {
  name     = "rg-orchard-demo-eus"
  location = var.location
  tags     = local.tags
}

resource "azurerm_container_registry" "main" {
  name                = var.acr_name
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}

resource "azurerm_kubernetes_cluster" "main" {
  name                   = "aks-orchard-demo-eus"
  resource_group_name    = azurerm_resource_group.main.name
  location               = azurerm_resource_group.main.location
  dns_prefix             = "orchard"
  kubernetes_version     = "1.36"
  sku_tier               = "Free"
  local_account_disabled = true
  tags                   = local.tags

  default_node_pool {
    name       = "system"
    vm_size    = "Standard_D2alds_v7"
    node_count = 2

    upgrade_settings {
      max_surge = "10%"
    }
  }

  # Required in version 5 of the Azure provider
  node_provisioning_profile {
    mode = "Manual"
  }

  identity {
    type = "SystemAssigned"
  }

  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.me.tenant_id
    azure_rbac_enabled = true
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
  }
}
