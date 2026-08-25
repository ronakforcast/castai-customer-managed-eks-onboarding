# CAST AI EKS Onboarding — Customer Step-by-Step Guide

This guide walks a customer through onboarding an **existing** AWS EKS cluster to CAST AI using the Terraform code in this repository. It follows a **two-team separation of duties**:

- **Security team**: owns IAM creation.
- **Platform team**: owns EKS and CAST AI component installation, but cannot create IAM.

---

## What this guide produces

1. IAM resources in the customer AWS account trusted by CAST AI.
2. CAST AI agent and controllers installed on the existing cluster.
3. The cluster showing `agentStatus: online` and `status: ready` in the CAST AI API.

> **Note on creating a cluster**: This repository does **not** create an EKS cluster for the customer. If you need a test cluster, see `terraform/examples/eks-cluster-test/`.

---

## Prerequisites

- An existing EKS cluster running in the target AWS account.
- AWS CLI installed and configured with credentials that can create IAM resources.
- `kubectl` installed and able to reach the target EKS cluster.
- `terraform` >= 1.5 installed.
- `helm` >= 3 installed (only needed if you install CAST AI outside Terraform).
- A CAST AI API key with permissions to register clusters.

---

## Repository layout

```
terraform/
├── security-team/                # Create IAM resources
├── platform-team/                # Register cluster with CAST AI and install components
├── modules/castai-platform/      # Reusable module used by platform-team
└── examples/eks-cluster-test/    # Optional: internal example for creating a test cluster
```

---

## Step 1 — Gather existing cluster details (platform team)

Collect the following from your existing EKS cluster:

| Value | How to get it | Example |
|---|---|---|
| AWS account ID | `aws sts get-caller-identity --query Account --output text` | `123456789012` |
| AWS region | The region where the cluster runs | `eu-west-1` |
| EKS cluster name | AWS Console → EKS, or `aws eks list-clusters` | `my-cluster` |
| VPC ID | AWS Console → EKS → cluster → Networking | `vpc-0abc1234567890def` |
| Private subnet IDs | AWS Console → VPC → Subnets | `["subnet-0abc...", "subnet-0def...", "subnet-0ghi..."]` |
| Cluster security group ID | AWS Console → EKS → cluster → Networking | `sg-0abc123def4567890` |

Make sure you can reach the cluster with kubectl:

```bash
aws eks update-kubeconfig --region eu-west-1 --name my-cluster
kubectl get nodes
```

---

## Step 2 — Discover CAST AI cluster ID and principal ARN (platform team)

Run the discovery script from the repository root:

```bash
export CASTAI_API_TOKEN="<your-castai-api-token>"
export CUSTOMER_IAM_DISCOVERY_ONLY=true
./run-customer-managed-iam-onboarding.sh
```

Save these two values. They are needed by the security team.

| Output | Example |
|---|---|
| `CASTAI_CLUSTER_ID` | `12345678-abcd-1234-efgh-123456789012` |
| `CASTAI_AWS_PRINCIPAL_ARN` | `arn:aws:iam::314064072940:user/castai-eks-user` |

---

## Step 3 — Create IAM resources (security team)

The security team creates the IAM role CAST AI will assume, the customer-managed policy, and the EC2 node role/instance profile.

```bash
cd terraform/security-team
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` with your values:

```hcl
aws_account_id = "123456789012"
aws_region     = "eu-west-1"

eks_cluster_name = "my-cluster"
eks_vpc_id       = "vpc-0abc1234567890def"

castai_cluster_id        = "12345678-abcd-1234-efgh-123456789012"
castai_aws_principal_arn = "arn:aws:iam::314064072940:user/castai-eks-user"
```

Apply:

```bash
terraform init
terraform plan
terraform apply
```

Save all Terraform outputs. The platform team needs them in the next step.

```bash
terraform output
```

Key outputs:

| Output | Example |
|---|---|
| `castai_role_name` | `castai-eks-my-cluster` |
| `castai_policy_arn` | `arn:aws:iam::123456789012:policy/CastEKSPolicy-my-cluster` |
| `castai_node_role_name` | `cast-my-cluster-eks-12345678` |
| `castai_instance_profile_name` | `cast-my-cluster-eks-12345678` |
| `castai_inline_policy_name` | `castai-user-policy-my-cluster` |

---

## Step 4 — Register the cluster and install CAST AI (platform team)

The platform team uses the IAM values from the security team to register the cluster with CAST AI and install the Helm chart.

```bash
cd terraform/platform-team
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` with your values:

```hcl
# AWS / EKS
aws_region                = "eu-west-1"
eks_cluster_name          = "my-cluster"
vpc_id                    = "vpc-0abc1234567890def"
private_subnets           = ["subnet-0abc123", "subnet-0def456", "subnet-0ghi789"]
cluster_security_group_id = "sg-0abc123def4567890"

# CAST AI
castai_api_token         = "castai_v1_..."  # paste your token here
# castai_api_url         = "https://api.cast.ai"        # optional
# castai_grpc_url        = "grpc.cast.ai:443"           # optional
# castai_kvisor_grpc_url = "kvisor.prod-master.cast.ai:443" # optional

castai_cluster_id        = "12345678-abcd-1234-efgh-123456789012"
castai_aws_principal_arn = "arn:aws:iam::314064072940:user/castai-eks-user"

# Pre-created IAM resources (from security-team outputs)
castai_role_name             = "castai-eks-my-cluster"
castai_policy_arn            = "arn:aws:iam::123456789012:policy/CastEKSPolicy-my-cluster"
castai_inline_policy_name    = "castai-user-policy-my-cluster"
castai_node_role_name        = "cast-my-cluster-eks-12345678"
castai_instance_profile_name = "cast-my-cluster-eks-12345678"

# Feature flags — set true for the components you want
install_umbrella             = true
install_autoscaler           = true
install_workload_autoscaler  = true
install_pod_mutator          = true
install_security_agent       = true
install_pod_pinner           = true
```

> **Security tip**: Do not commit `terraform.tfvars`. It is already listed in `.gitignore`.

Apply:

```bash
terraform init
terraform plan
terraform apply
```

### What Terraform does

- Validates the IAM role, policy, instance profile, and EKS access entry exist.
- Registers the cluster with CAST AI.
- Creates the default CAST AI node configuration.
- Installs the CAST AI umbrella Helm chart in namespace `castai-agent`.

---

## Step 5 — Verify onboarding

### 5.1 Check CAST AI API

```bash
export CASTAI_API_TOKEN="<your-token>"
curl -fsSL -H "X-API-Key: $CASTAI_API_TOKEN" \
  "https://api.cast.ai/v1/kubernetes/external-clusters/<your-cluster-id>" | \
  python3 -m json.tool
```

Expected values:

```json
{
  "status": "ready",
  "agentStatus": "online",
  "eks": {
    "accountId": "123456789012",
    "region": "eu-west-1",
    "assumeRoleArn": "arn:aws:iam::123456789012:role/castai-eks-my-cluster"
  }
}
```

### 5.2 Check pods

```bash
kubectl get pods -n castai-agent
```

All pods should be `Running`.

### 5.3 Check Helm release

```bash
helm status castai -n castai-agent
```

---

## Troubleshooting

### `terraform plan` or `apply` is slow or times out

The CAST AI provider and Helm provider both talk to remote APIs. If your execution environment kills long-running processes:

- Set `wait = false` on `helm_release` resources (already set in this module).
- Set `wait_for_cluster_ready = false` on `castai_eks_cluster` (already set in this module).
- Run targeted applies:
  ```bash
  terraform apply -target=module.castai_platform.module.castai-eks-cluster.castai_eks_cluster.my_castai_cluster
  ```

### CAST AI rejects the assume role with missing `ec2:RunInstances` permission

Error example:

```
missing permissions for actions: ec2:RunInstances/arn:aws:ec2:eu-west-1:<account>:instance/*
```

Fix: make sure the customer-managed policy `CastEKSPolicy-<cluster>` includes `arn:aws:ec2:*:<account>:instance/*` in its `RunInstancesPermissions` statement. Re-run `terraform apply` in `terraform/security-team`.

### Helm release already exists when Terraform tries to create it

If you manually installed CAST AI before running Terraform, import the release into Terraform state:

```bash
cd terraform/platform-team
terraform import 'module.castai_platform.helm_release.castai[0]' castai-agent/castai
```

### `assume_role_arn` shows `credentials-drift-detected-force-apply`

This happens when CAST AI has not yet accepted the assume role ARN. After the security-team IAM is correct, run `terraform apply` in `terraform/platform-team` again, or register the ARN directly via the CAST AI API:

```bash
export CASTAI_API_TOKEN="<token>"
curl -X POST -H "X-API-Key: $CASTAI_API_TOKEN" -H "Content-Type: application/json" \
  -d '{"eks":{"assumeRoleArn":"arn:aws:iam::<account>:role/castai-eks-<cluster>"}}' \
  "https://api.cast.ai/v1/kubernetes/external-clusters/<cluster-id>"
```

---

## Security boundary summary

| Action | Security team | Platform team |
|---|---|---|
| Create IAM roles / policies / instance profile | ✅ | ❌ |
| Create EKS access entry for CAST AI node role | ✅ | ❌ |
| Read IAM resources for validation | ✅ | ✅ |
| Register cluster and assume role ARN with CAST AI | ❌ | ✅ |
| Install CAST AI Helm charts | ❌ | ✅ |

---

## Next steps

Once the cluster shows `status: ready` and `agentStatus: online`:

- Log in to the CAST AI console and confirm the cluster is visible.
- Enable autoscaler policies from the console.
- Optionally add workload autoscaler or security policies.
