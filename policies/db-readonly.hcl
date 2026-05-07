# Allows generating read-only dynamic PostgreSQL credentials
path "database/creds/readonly" {
  capabilities = ["read"]
}

# Allows reading static app config from KV v2
path "secret/data/app/*" {
  capabilities = ["read"]
}

# Allows renewing own token and leases
path "auth/token/renew-self" {
  capabilities = ["update"]
}

path "sys/leases/renew" {
  capabilities = ["update"]
}
