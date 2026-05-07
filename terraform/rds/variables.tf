variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}

variable "vpc_id" {
  description = "VPC ID (from EKS state)"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs (from EKS state)"
  type        = list(string)
}

variable "eks_node_sg_id" {
  description = "EKS node security group ID (to allow DB access)"
  type        = string
}

variable "db_name" {
  description = "Initial database name"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Vault root username for the database (Vault will manage all app credentials)"
  type        = string
  default     = "vault_root"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "db_allocated_storage" {
  description = "Storage in GB"
  type        = number
  default     = 20
}

variable "cluster_name" {
  description = "EKS cluster name (used for naming)"
  type        = string
  default     = "vault-k8s"
}
