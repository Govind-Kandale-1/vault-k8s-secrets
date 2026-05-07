output "kubernetes_auth_path" {
  description = "Vault Kubernetes auth mount path"
  value       = vault_auth_backend.kubernetes.path
}

output "database_mount_path" {
  description = "Vault database secrets engine mount path"
  value       = vault_mount.database.path
}

output "kv_mount_path" {
  description = "Vault KV v2 mount path"
  value       = vault_mount.kv.path
}

output "approle_cicd_role_id" {
  description = "AppRole role ID for CI/CD pipelines"
  value       = vault_approle_auth_backend_role.cicd.role_id
  sensitive   = true
}
