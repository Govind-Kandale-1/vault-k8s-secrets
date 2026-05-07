# Allows generating read-write dynamic PostgreSQL credentials
path "database/creds/readwrite" {
  capabilities = ["read"]
}

path "database/creds/readonly" {
  capabilities = ["read"]
}

path "secret/data/app/*" {
  capabilities = ["read", "create", "update"]
}

path "secret/metadata/app/*" {
  capabilities = ["list", "read"]
}

path "auth/token/renew-self" {
  capabilities = ["update"]
}

path "sys/leases/renew" {
  capabilities = ["update"]
}
