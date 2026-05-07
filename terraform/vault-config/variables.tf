variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "vault-k8s"
}

variable "db_host" {
  description = "RDS PostgreSQL host"
  type        = string
}

variable "db_port" {
  description = "RDS PostgreSQL port"
  type        = number
  default     = 5432
}

variable "db_name" {
  description = "Database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Vault root username for PostgreSQL"
  type        = string
  default     = "vault_root"
}

variable "db_password_secret_arn" {
  description = "ARN of Secrets Manager secret with root DB password"
  type        = string
}

# Dynamic cred TTLs
variable "db_default_ttl" {
  description = "Default TTL for dynamic DB credentials"
  type        = string
  default     = "1h"
}

variable "db_max_ttl" {
  description = "Max TTL for dynamic DB credentials"
  type        = string
  default     = "24h"
}

# Kubernetes namespaces that use Vault
variable "app_namespaces" {
  description = "Kubernetes namespaces allowed to use Vault"
  type        = list(string)
  default     = ["default", "app", "monitoring"]
}
