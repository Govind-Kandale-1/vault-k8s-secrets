CLUSTER_NAME   ?= vault-k8s
AWS_REGION     ?= us-east-1
VAULT_NS       ?= vault
VAULT_ADDR     ?= http://localhost:8200

.PHONY: help bootstrap eks-init eks-plan eks-apply rds-apply \
        vault-deploy vault-init vault-config vault-port-forward \
        demo-deploy demo-test clean

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*##' Makefile | awk 'BEGIN{FS=":.*## "}{printf "  %-20s %s\n", $$1, $$2}'

# ── Setup ─────────────────────────────────────────────────────────────────────

bootstrap: ## Create S3 + DynamoDB Terraform backend (run once)
	bash scripts/bootstrap-backend.sh

# ── EKS + RDS ─────────────────────────────────────────────────────────────────

eks-init: ## Terraform init for EKS module
	terraform -chdir=terraform/eks init

eks-plan: ## Terraform plan for EKS
	terraform -chdir=terraform/eks plan

eks-apply: ## Terraform apply EKS (creates cluster, KMS, IRSA)
	terraform -chdir=terraform/eks apply

rds-init: ## Terraform init for RDS module
	terraform -chdir=terraform/rds init

rds-apply: ## Terraform apply RDS (PostgreSQL)
	@VPC_ID=$$(terraform -chdir=terraform/eks output -raw vpc_id); \
	SUBNETS=$$(terraform -chdir=terraform/eks output -json private_subnet_ids); \
	terraform -chdir=terraform/rds apply \
	  -var="vpc_id=$$VPC_ID" \
	  -var="private_subnet_ids=$$SUBNETS"

# ── Vault Deployment ───────────────────────────────────────────────────────────

vault-deploy: ## Deploy Vault via Helm (HA + KMS unseal)
	@VAULT_IRSA_ROLE_ARN=$$(terraform -chdir=terraform/eks output -raw vault_irsa_role_arn); \
	KMS_KEY_ID=$$(terraform -chdir=terraform/eks output -raw kms_key_id); \
	sed -e "s|\$${VAULT_IRSA_ROLE_ARN}|$$VAULT_IRSA_ROLE_ARN|g" \
	    -e "s|\$${AWS_REGION}|$(AWS_REGION)|g" \
	    -e "s|\$${KMS_KEY_ID}|$$KMS_KEY_ID|g" \
	    helm/vault-values.yaml > /tmp/vault-values-rendered.yaml; \
	kubectl apply -f kubernetes/namespaces.yaml; \
	helm repo add hashicorp https://helm.releases.hashicorp.com; \
	helm repo update; \
	helm upgrade --install vault hashicorp/vault \
	  --namespace $(VAULT_NS) \
	  --values /tmp/vault-values-rendered.yaml \
	  --wait --timeout 10m
	@echo "Vault deployed. Run 'make vault-init' to initialize."

vault-init: ## Initialize Vault (run once after first deploy)
	bash scripts/vault-init.sh

vault-port-forward: ## Port-forward Vault UI to localhost:8200
	kubectl port-forward -n $(VAULT_NS) svc/vault 8200:8200

# ── Vault Config (Terraform) ──────────────────────────────────────────────────

vault-config-init: ## Terraform init for vault-config module
	terraform -chdir=terraform/vault-config init

vault-config-plan: ## Plan Vault configuration (auth methods, engines, policies)
	@DB_HOST=$$(terraform -chdir=terraform/rds output -raw db_host); \
	DB_SECRET_ARN=$$(terraform -chdir=terraform/rds output -raw db_password_secret_arn); \
	terraform -chdir=terraform/vault-config plan \
	  -var="db_host=$$DB_HOST" \
	  -var="db_password_secret_arn=$$DB_SECRET_ARN"

vault-config: ## Apply Vault configuration
	@DB_HOST=$$(terraform -chdir=terraform/rds output -raw db_host); \
	DB_SECRET_ARN=$$(terraform -chdir=terraform/rds output -raw db_password_secret_arn); \
	terraform -chdir=terraform/vault-config apply \
	  -var="db_host=$$DB_HOST" \
	  -var="db_password_secret_arn=$$DB_SECRET_ARN"

# ── Demo App ──────────────────────────────────────────────────────────────────

demo-deploy: ## Deploy the Vault Agent Injector demo app
	@DB_HOST=$$(terraform -chdir=terraform/rds output -raw db_host); \
	sed "s/REPLACE_WITH_RDS_HOST/$$DB_HOST/g" \
	  kubernetes/demo-app/deployment.yaml | kubectl apply -f -
	kubectl apply -f kubernetes/demo-app/serviceaccount.yaml

demo-test: ## Call the demo app health endpoint (shows dynamic DB username)
	@POD=$$(kubectl get pod -n app -l app=vault-demo-app -o jsonpath='{.items[0].metadata.name}'); \
	kubectl exec -n app $$POD -- curl -s http://localhost:8080/health

# ── Teardown ──────────────────────────────────────────────────────────────────

clean: ## Destroy all infrastructure (EKS, RDS, Vault config)
	@echo "WARNING: This will destroy all infrastructure. Press Ctrl-C to cancel..."
	@sleep 5
	terraform -chdir=terraform/vault-config destroy -auto-approve || true
	helm uninstall vault -n $(VAULT_NS) || true
	terraform -chdir=terraform/rds destroy -auto-approve || true
	terraform -chdir=terraform/eks destroy -auto-approve || true
