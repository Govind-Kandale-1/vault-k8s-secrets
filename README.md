# vault-k8s-secrets

Production-grade HashiCorp Vault on Kubernetes — dynamic PostgreSQL credentials, KMS auto-unseal, Vault Agent Injector, and all configuration managed as code with Terraform.

## Architecture

```
┌──────────────────────────────────────────────────────────────────────┐
│  GitHub Actions (CI/CD)                                              │
│  ┌─────────────┐  ┌──────────────────┐  ┌────────────────────────┐  │
│  │ EKS + RDS   │  │  Vault Helm      │  │  Vault Config          │  │
│  │ Terraform   │  │  Deploy          │  │  (Terraform provider)  │  │
│  └──────┬──────┘  └───────┬──────────┘  └───────────┬────────────┘  │
└─────────┼─────────────────┼─────────────────────────┼───────────────┘
          │                 │                         │
          ▼                 ▼                         ▼
┌─────────────────────────────────────────────────────────────────────┐
│  AWS                                                                │
│                                                                     │
│  ┌────────────────────────────────────────────────────────────┐     │
│  │  EKS Cluster (vault-k8s)                                   │     │
│  │                                                            │     │
│  │  ┌──────────────────────────────────────────────────────┐  │     │
│  │  │  Vault HA (3 replicas, Raft storage)                 │  │     │
│  │  │  • KMS auto-unseal (no manual key shares)            │  │     │
│  │  │  • Kubernetes auth method                            │  │     │
│  │  │  • PostgreSQL dynamic credentials engine             │  │     │
│  │  │  • KV v2 for static secrets                          │  │     │
│  │  │  • Vault Agent Injector (sidecar)                    │  │     │
│  │  │  • Audit logs → /vault/logs/audit.log                │  │     │
│  │  └──────────────────────────────────────────────────────┘  │     │
│  │                                                            │     │
│  │  ┌──────────────────────────────────────────────────────┐  │     │
│  │  │  Demo App (namespace: app)                           │  │     │
│  │  │  • SA: vault-demo-app (bound to Vault K8s role)      │  │     │
│  │  │  • Vault Agent sidecar injects DB creds at startup   │  │     │
│  │  │  • App reads /vault/secrets/db-creds — zero env vars │  │     │
│  │  └──────────────────────────────────────────────────────┘  │     │
│  └────────────────────────────────────────────────────────────┘     │
│                                                                     │
│  ┌────────────────────┐   ┌──────────────────────────────────────┐  │
│  │  RDS PostgreSQL 15 │   │  AWS KMS (vault auto-unseal key)     │  │
│  │  Private subnet    │   │  Key rotation enabled                │  │
│  │  Dynamic creds via │   │  IRSA — Vault pod assumes role       │  │
│  │  Vault (30m TTL)   │   └──────────────────────────────────────┘  │
│  └────────────────────┘                                             │
└─────────────────────────────────────────────────────────────────────┘
```

## Key Concepts Demonstrated

| Feature | What it shows |
|---|---|
| **KMS Auto-Unseal** | Vault never needs manual unseal keys on restart — uses AWS KMS |
| **Raft HA (3 replicas)** | Production-grade Vault cluster with built-in storage |
| **Dynamic DB Credentials** | Vault creates short-lived (30m) PostgreSQL users per request, then drops them |
| **Vault Agent Injector** | Sidecar injects secrets as files — zero secrets in K8s Secrets or env vars |
| **Kubernetes Auth** | Pods authenticate using their service account JWT — no static tokens |
| **Terraform Vault Provider** | All policies, auth methods, and secret engines defined as code |
| **Least-Privilege Policies** | Three tiers: `db-readonly`, `db-readwrite`, `db-app` (narrowest access) |
| **AppRole for CI/CD** | Pipeline authenticates without a long-lived token |
| **Audit Logging** | Every Vault request logged to file, collected by CloudWatch |

## Prerequisites

- AWS CLI configured with admin access
- Terraform >= 1.6
- kubectl
- Helm >= 3.x
- make

## Quick Start

### 1. Bootstrap Terraform Backend

```bash
export AWS_REGION=us-east-1
make bootstrap
```

### 2. Deploy EKS + RDS

```bash
make eks-init
make eks-apply    # ~15 min — creates VPC, EKS cluster, KMS key, IRSA role

make rds-init
make rds-apply    # ~10 min — creates PostgreSQL RDS in private subnet
```

### 3. Deploy Vault

```bash
make vault-deploy  # Helm install Vault HA with KMS auto-unseal
make vault-init    # Initialize Vault — recovery keys saved to Secrets Manager
```

### 4. Configure Vault (as code)

```bash
export VAULT_ADDR=http://localhost:8200  # after port-forward
export VAULT_TOKEN=$(aws secretsmanager get-secret-value \
  --secret-id vault-k8s/vault/root-token --query SecretString --output text)

make vault-config-init
make vault-config   # Creates K8s auth, DB engine, roles, policies via Terraform
```

### 5. Deploy Demo App and Test

```bash
make demo-deploy
make demo-test      # Prints: "OK — connected as v-app-AbC1dEfG" (dynamic username)
```

The dynamic username changes every time a new credential is issued. The old one is automatically revoked when the lease expires.

## Project Structure

```
vault-k8s-secrets/
├── terraform/
│   ├── eks/            # EKS cluster, VPC, KMS key, IRSA role
│   ├── rds/            # PostgreSQL RDS, security groups, bootstrap password
│   └── vault-config/   # Vault configuration via Terraform Vault provider
│       ├── main.tf     # Auth methods, DB engine, KV, AppRole
│       ├── variables.tf
│       └── outputs.tf
├── helm/
│   └── vault-values.yaml   # Vault Helm values (HA, KMS unseal, Prometheus)
├── kubernetes/
│   ├── namespaces.yaml
│   └── demo-app/
│       ├── deployment.yaml      # Vault Agent Injector annotations
│       └── serviceaccount.yaml
├── policies/
│   ├── db-readonly.hcl
│   ├── db-readwrite.hcl
│   ├── db-app.hcl
│   └── monitoring.hcl
├── scripts/
│   ├── bootstrap-backend.sh
│   └── vault-init.sh
├── monitoring/
│   └── vault-dashboard.json    # Grafana dashboard (import ID: vault-ops)
├── .github/workflows/
│   ├── terraform-eks.yml       # Plan on PR, apply on merge
│   ├── vault-deploy.yml        # Helm deploy on helm/** changes
│   └── vault-config.yml        # Vault config on terraform/vault-config/** changes
└── Makefile
```

## Dynamic Credentials — How It Works

```
Pod startup
    │
    ▼
Vault Agent sidecar
    │  authenticates using K8s SA JWT
    ▼
Vault Kubernetes Auth
    │  validates JWT, returns short-lived Vault token
    ▼
Vault Database Engine
    │  CREATE ROLE "v-app-AbC1dEfG" WITH LOGIN PASSWORD '...' VALID UNTIL '<30m>';
    ▼
Vault Agent writes /vault/secrets/db-creds
    │
    ▼
App reads file — connects to PostgreSQL as "v-app-AbC1dEfG"

After 30 minutes:
Vault Engine → DROP ROLE "v-app-AbC1dEfG";   ← credential is gone
Vault Agent  → fetches new credential         ← app reconnects transparently
```

## GitHub Actions Secrets Required

| Secret | Description |
|---|---|
| `AWS_GITHUB_ACTIONS_ROLE` | IAM role ARN for GitHub OIDC |
| `VAULT_ADDR` | Vault API address (for vault-config workflow) |
| `VAULT_TOKEN` | Vault token (rotate after setup) |
| `DB_HOST` | RDS endpoint |
| `DB_PASSWORD_SECRET_ARN` | ARN of root DB password in Secrets Manager |

## Grafana Dashboard

Import `monitoring/vault-dashboard.json` into Grafana (Prometheus datasource required).

Panels: Vault health, token request rate, active leases, request latency P99/P50, DB credential requests, Raft commit latency, seal status.

## Teardown

```bash
make clean  # Destroys all infrastructure — prompts before proceeding
```
