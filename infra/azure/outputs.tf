output "resource_group" { value = azurerm_resource_group.main.name }
output "cluster" { value = azurerm_kubernetes_cluster.main.name }
output "registry" { value = azurerm_container_registry.main.login_server }
output "backup_account" { value = azurerm_storage_account.backups.name }
output "database_client_id" { value = azurerm_user_assigned_identity.database.client_id }
output "github_client_ids" { value = { for k, v in azurerm_user_assigned_identity.github : k => v.client_id } }
