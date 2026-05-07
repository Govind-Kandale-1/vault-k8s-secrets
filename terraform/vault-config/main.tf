data "aws_secretsmanager_secret_version" "db_root_password" {
  secret_id = var.db_password_secret_arn
}

# ─── AUDIT DEVICE (CloudWatch via file sink — picked up by fluentd) ───────────

resource "vault_audit" "file" {
  type = "file"
  path = "file"

  options = {
    file_path = "/vault/logs/audit.log"
  }
}

# ─── KUBERNETES AUTH METHOD ───────────────────────────────────────────────────
# Pods authenticate to Vault using their K8s service account JWT.
# Vault validates the JWT against the K8s API server.

resource "vault_auth_backend" "kubernetes" {
  type = "kubernetes"
  path = "kubernetes"
}

resource "vault_kubernetes_auth_backend_config" "main" {
  backend            = vault_auth_backend.kubernetes.path
  kubernetes_host    = "https://kubernetes.default.svc"
  # Vault reads the cluster's CA and JWT from the mounted service account
  disable_iss_validation = true
}

# ─── POSTGRESQL DATABASE SECRETS ENGINE ───────────────────────────────────────

resource "vault_mount" "database" {
  path = "database"
  type = "database"
}

resource "vault_database_secret_backend_connection" "postgres" {
  backend       = vault_mount.database.path
  name          = "postgres"
  allowed_roles = ["readonly", "readwrite", "app-role"]

  postgresql {
    connection_url = "postgresql://{{username}}:{{password}}@${var.db_host}:${var.db_port}/${var.db_name}"
    username       = var.db_username
    password       = data.aws_secretsmanager_secret_version.db_root_password.secret_string
    max_open_connections = 5
  }
}

# Read-only role — SELECT on all tables in public schema
resource "vault_database_secret_backend_role" "readonly" {
  backend             = vault_mount.database.path
  name                = "readonly"
  db_name             = vault_database_secret_backend_connection.postgres.name
  default_ttl         = var.db_default_ttl
  max_ttl             = var.db_max_ttl

  creation_statements = [
    "CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';",
    "GRANT CONNECT ON DATABASE ${var.db_name} TO \"{{name}}\";",
    "GRANT USAGE ON SCHEMA public TO \"{{name}}\";",
    "GRANT SELECT ON ALL TABLES IN SCHEMA public TO \"{{name}}\";",
    "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO \"{{name}}\";",
  ]

  revocation_statements = [
    "REVOKE ALL ON ALL TABLES IN SCHEMA public FROM \"{{name}}\";",
    "REVOKE USAGE ON SCHEMA public FROM \"{{name}}\";",
    "REVOKE CONNECT ON DATABASE ${var.db_name} FROM \"{{name}}\";",
    "DROP ROLE IF EXISTS \"{{name}}\";",
  ]
}

# Read-write role — full DML on all tables
resource "vault_database_secret_backend_role" "readwrite" {
  backend             = vault_mount.database.path
  name                = "readwrite"
  db_name             = vault_database_secret_backend_connection.postgres.name
  default_ttl         = var.db_default_ttl
  max_ttl             = var.db_max_ttl

  creation_statements = [
    "CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';",
    "GRANT CONNECT ON DATABASE ${var.db_name} TO \"{{name}}\";",
    "GRANT USAGE ON SCHEMA public TO \"{{name}}\";",
    "GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO \"{{name}}\";",
    "GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO \"{{name}}\";",
    "ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO \"{{name}}\";",
  ]

  revocation_statements = [
    "REVOKE ALL ON ALL TABLES IN SCHEMA public FROM \"{{name}}\";",
    "REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM \"{{name}}\";",
    "REVOKE USAGE ON SCHEMA public FROM \"{{name}}\";",
    "REVOKE CONNECT ON DATABASE ${var.db_name} FROM \"{{name}}\";",
    "DROP ROLE IF EXISTS \"{{name}}\";",
  ]
}

# App role — limited to app-specific tables, shortest TTL
resource "vault_database_secret_backend_role" "app_role" {
  backend             = vault_mount.database.path
  name                = "app-role"
  db_name             = vault_database_secret_backend_connection.postgres.name
  default_ttl         = "30m"
  max_ttl             = "2h"

  creation_statements = [
    "CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';",
    "GRANT CONNECT ON DATABASE ${var.db_name} TO \"{{name}}\";",
    "GRANT USAGE ON SCHEMA public TO \"{{name}}\";",
    "GRANT SELECT, INSERT, UPDATE ON TABLE orders, products TO \"{{name}}\";",
  ]

  revocation_statements = [
    "REVOKE ALL ON ALL TABLES IN SCHEMA public FROM \"{{name}}\";",
    "REVOKE USAGE ON SCHEMA public FROM \"{{name}}\";",
    "REVOKE CONNECT ON DATABASE ${var.db_name} FROM \"{{name}}\";",
    "DROP ROLE IF EXISTS \"{{name}}\";",
  ]
}

# ─── VAULT POLICIES ───────────────────────────────────────────────────────────

resource "vault_policy" "db_readonly" {
  name   = "db-readonly"
  policy = file("${path.module}/../../policies/db-readonly.hcl")
}

resource "vault_policy" "db_readwrite" {
  name   = "db-readwrite"
  policy = file("${path.module}/../../policies/db-readwrite.hcl")
}

resource "vault_policy" "db_app" {
  name   = "db-app"
  policy = file("${path.module}/../../policies/db-app.hcl")
}

resource "vault_policy" "monitoring" {
  name   = "monitoring"
  policy = file("${path.module}/../../policies/monitoring.hcl")
}

# ─── KUBERNETES AUTH ROLES ────────────────────────────────────────────────────
# Each role binds a K8s service account → Vault policy → secret access.

resource "vault_kubernetes_auth_backend_role" "app" {
  backend                          = vault_auth_backend.kubernetes.path
  role_name                        = "app"
  bound_service_account_names      = ["vault-demo-app"]
  bound_service_account_namespaces = ["app", "default"]
  token_ttl                        = 3600
  token_max_ttl                    = 7200
  token_policies                   = [vault_policy.db_app.name]
}

resource "vault_kubernetes_auth_backend_role" "readonly" {
  backend                          = vault_auth_backend.kubernetes.path
  role_name                        = "readonly"
  bound_service_account_names      = ["vault-readonly"]
  bound_service_account_namespaces = var.app_namespaces
  token_ttl                        = 3600
  token_policies                   = [vault_policy.db_readonly.name]
}

resource "vault_kubernetes_auth_backend_role" "monitoring" {
  backend                          = vault_auth_backend.kubernetes.path
  role_name                        = "monitoring"
  bound_service_account_names      = ["prometheus"]
  bound_service_account_namespaces = ["monitoring"]
  token_ttl                        = 3600
  token_policies                   = [vault_policy.monitoring.name]
}

# ─── APPROLE AUTH (for CI/CD pipelines) ──────────────────────────────────────

resource "vault_auth_backend" "approle" {
  type = "approle"
  path = "approle"
}

resource "vault_approle_auth_backend_role" "cicd" {
  backend        = vault_auth_backend.approle.path
  role_name      = "cicd"
  token_policies = [vault_policy.db_readonly.name]
  token_ttl      = 1800
  token_max_ttl  = 3600

  # Bind to specific CIDR ranges in production
  secret_id_num_uses = 1
  token_num_uses     = 10
}

# ─── KV V2 SECRET ENGINE (for static app config) ─────────────────────────────

resource "vault_mount" "kv" {
  path    = "secret"
  type    = "kv"
  options = { version = "2" }
}

resource "vault_kv_secret_v2" "app_config" {
  mount = vault_mount.kv.path
  name  = "app/config"

  data_json = jsonencode({
    app_env    = "production"
    log_level  = "info"
    feature_x  = "enabled"
  })
}
