# Monitoring policy — Prometheus can scrape Vault metrics
path "sys/metrics" {
  capabilities = ["read"]
}

path "sys/health" {
  capabilities = ["read", "sudo"]
}
