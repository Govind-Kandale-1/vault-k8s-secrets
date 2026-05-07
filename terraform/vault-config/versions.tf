terraform {
  required_version = ">= 1.6.0"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 4.0"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "vault-k8s-tfstate"
    key            = "vault-config/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "vault-k8s-tflock"
  }
}

# Vault provider — address and token come from CI env vars:
#   VAULT_ADDR, VAULT_TOKEN
provider "vault" {}

provider "aws" {
  region = var.aws_region
}
