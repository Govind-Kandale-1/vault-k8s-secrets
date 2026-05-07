# Application policy — short-lived app-role creds only
path "database/creds/app-role" {
  capabilities = ["read"]
}

path "secret/data/app/config" {
  capabilities = ["read"]
}

path "auth/token/renew-self" {
  capabilities = ["update"]
}

path "sys/leases/renew" {
  capabilities = ["update"]
}
