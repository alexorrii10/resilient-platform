data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 5
  special = false
  upper   = false
}

locals {
  unique = "${var.name}${random_string.suffix.result}"
}

resource "azurerm_resource_group" "main" {
  name     = "rg-${var.name}"
  location = var.location
}

resource "azurerm_consumption_budget_resource_group" "main" {
  name              = "budget-${var.name}"
  resource_group_id = azurerm_resource_group.main.id
  amount            = var.budget_eur
  time_grain        = "Monthly"
  time_period { start_date = var.budget_start }

  dynamic "notification" {
    for_each = [50, 80, 100]
    content {
      threshold      = notification.value
      operator       = "GreaterThanOrEqualTo"
      contact_emails = [var.budget_email]
    }
  }
}

# --- Network -----------------------------------------------------------------

resource "azurerm_virtual_network" "main" {
  name                = "vnet-${var.name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  address_space       = ["10.20.0.0/16"]
}

resource "azurerm_subnet" "nodes" {
  name                 = "nodes"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.20.0.0/22"]

  # Lets the cluster reach the backups and the secrets, which are closed to the Internet.
  service_endpoint { service = "Microsoft.Storage" }
  service_endpoint { service = "Microsoft.KeyVault" }
}

# --- Kubernetes ----------------------------------------------------------------

resource "azurerm_user_assigned_identity" "cluster" {
  name                = "id-${var.name}-cluster"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
}

resource "azurerm_role_assignment" "cluster_network" {
  scope                = azurerm_subnet.nodes.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

resource "azurerm_kubernetes_cluster" "main" {
  name                      = "aks-${var.name}"
  resource_group_name       = azurerm_resource_group.main.name
  node_resource_group       = "rg-${var.name}-nodes"
  location                  = var.location
  dns_prefix                = var.name
  sku_tier                  = "Free" # no uptime guarantee; enough for a test of a few days
  automatic_upgrade_channel = "patch"
  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  local_account_disabled    = true

  default_node_pool {
    name           = "system"
    vm_size        = var.node_size
    node_count     = var.node_count
    zones          = ["1", "2", "3"]
    vnet_subnet_id = azurerm_subnet.nodes.id
    upgrade_settings { max_surge = "1" }
  }

  # Fixed nodes: automatic provisioning would hide the cost and the node-failure test.
  node_provisioning_profile { mode = "Manual" }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  api_server_access_profile { authorized_ip_ranges = var.authorized_ip_ranges }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "cilium" # policies are enforced, not just accepted
    network_data_plane  = "cilium"
  }

  depends_on = [azurerm_role_assignment.cluster_network]
}

resource "azurerm_role_assignment" "me_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}

# --- Images --------------------------------------------------------------------

resource "azurerm_container_registry" "main" {
  name                = "acr${local.unique}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  sku                 = "Basic"
  admin_enabled       = false
}

resource "azurerm_role_assignment" "pull_images" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
}

# --- Backups ---------------------------------------------------------------------

resource "azurerm_storage_account" "backups" {
  name                            = "st${local.unique}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "ZRS"
  shared_access_key_enabled       = false # only identities, no keys
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
  blob_properties {
    delete_retention_policy { days = 7 }
  }
  # Only the cluster and the person who runs Terraform. Single addresses go without /32.
  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices"]
    ip_rules                   = [for r in var.authorized_ip_ranges : trimsuffix(r, "/32")]
    virtual_network_subnet_ids = [azurerm_subnet.nodes.id]
  }
}

resource "azurerm_storage_container" "backups" {
  name               = "backups"
  storage_account_id = azurerm_storage_account.backups.id
}

resource "azurerm_user_assigned_identity" "database" {
  name                = "id-${var.name}-database"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
}

resource "azurerm_role_assignment" "database_backups" {
  scope                = azurerm_storage_container.backups.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.database.principal_id
}

# Workload Identity: only the service account "db" of the namespace "reservations" may use it.
resource "azurerm_federated_identity_credential" "database" {
  name                      = "db-service-account"
  user_assigned_identity_id = azurerm_user_assigned_identity.database.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azurerm_kubernetes_cluster.main.oidc_issuer_url
  subject                   = "system:serviceaccount:reservations:db"
}

# --- Secrets -----------------------------------------------------------------------

resource "azurerm_key_vault" "main" {
  name                       = "kv-${local.unique}"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = var.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false # this environment is destroyed after every session
  network_acls {
    default_action             = "Deny"
    bypass                     = "AzureServices"
    ip_rules                   = var.authorized_ip_ranges
    virtual_network_subnet_ids = [azurerm_subnet.nodes.id]
  }
}

# --- GitHub Actions without permanent keys -----------------------------------------

# Two identities on purpose. The code of a pull request runs before anyone approves it, so the one
# it can use only reads. Writing requires the `production` environment, with manual approval.
locals {
  github = {
    plan  = { subject = "pull_request", roles = ["Reader"] }
    apply = { subject = "environment:production", roles = ["Contributor", "Role Based Access Control Administrator"] }
  }
}

resource "azurerm_user_assigned_identity" "github" {
  for_each            = local.github
  name                = "id-${var.name}-github-${each.key}"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
}

resource "azurerm_federated_identity_credential" "github" {
  for_each                  = local.github
  name                      = "github-${each.key}"
  user_assigned_identity_id = azurerm_user_assigned_identity.github[each.key].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  subject                   = "repo:${var.github_repository}:${each.value.subject}"
}

resource "azurerm_role_assignment" "github" {
  for_each = merge([for k, v in local.github : { for r in v.roles : "${k}-${r}" => { who = k, role = r } }]...)

  scope                = azurerm_resource_group.main.id
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.github[each.value.who].principal_id
}
