#!/usr/bin/env bash
# Bootstrap Vault after first deployment.
# Run once — Vault auto-unseal via KMS handles subsequent restarts.
set -euo pipefail

VAULT_NS="${VAULT_NS:-vault}"
VAULT_POD="${VAULT_POD:-vault-0}"

echo "==> Waiting for Vault pod to be Running..."
kubectl wait pod/"${VAULT_POD}" -n "${VAULT_NS}" \
  --for=condition=Ready --timeout=120s

echo "==> Checking Vault status..."
STATUS=$(kubectl exec -n "${VAULT_NS}" "${VAULT_POD}" -- vault status -format=json 2>/dev/null || true)

INITIALIZED=$(echo "${STATUS}" | python3 -c "import sys,json; print(json.load(sys.stdin).get('initialized', False))" 2>/dev/null || echo "false")

if [ "${INITIALIZED}" = "True" ]; then
  echo "==> Vault is already initialized. Nothing to do."
  exit 0
fi

echo "==> Initializing Vault with KMS auto-unseal (no key shares needed)..."
INIT_OUTPUT=$(kubectl exec -n "${VAULT_NS}" "${VAULT_POD}" -- \
  vault operator init \
    -recovery-shares=5 \
    -recovery-threshold=3 \
    -format=json)

# Store recovery keys in AWS Secrets Manager (NOT in git)
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGION="${AWS_REGION:-us-east-1}"

aws secretsmanager put-secret-value \
  --secret-id "vault-k8s/vault/recovery-keys" \
  --secret-string "${INIT_OUTPUT}" \
  --region "${REGION}" || \
aws secretsmanager create-secret \
  --name "vault-k8s/vault/recovery-keys" \
  --description "Vault recovery keys — store securely, never commit to git" \
  --secret-string "${INIT_OUTPUT}" \
  --region "${REGION}"

echo "==> Recovery keys saved to Secrets Manager: vault-k8s/vault/recovery-keys"

ROOT_TOKEN=$(echo "${INIT_OUTPUT}" | python3 -c "import sys,json; print(json.load(sys.stdin)['root_token'])")
echo "==> Root token saved to Secrets Manager."

aws secretsmanager put-secret-value \
  --secret-id "vault-k8s/vault/root-token" \
  --secret-string "${ROOT_TOKEN}" \
  --region "${REGION}" || \
aws secretsmanager create-secret \
  --name "vault-k8s/vault/root-token" \
  --description "Vault root token — rotate after initial setup" \
  --secret-string "${ROOT_TOKEN}" \
  --region "${REGION}"

echo ""
echo "==> Vault initialized successfully!"
echo "    Root token:    aws secretsmanager get-secret-value --secret-id vault-k8s/vault/root-token"
echo "    Recovery keys: aws secretsmanager get-secret-value --secret-id vault-k8s/vault/recovery-keys"
echo ""
echo "==> Next step: run 'make vault-config' to apply Terraform Vault configuration."
