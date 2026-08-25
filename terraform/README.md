# CAST AI EKS onboarding — two-team Terraform

This directory contains a Terraform implementation of the customer-managed IAM onboarding workflow for CAST AI on EKS.

## What problem this solves

CAST AI needs IAM permissions in your AWS account to manage and optimize your EKS cluster. In many organizations, the **security team owns IAM** and does not allow the **platform team** to create roles, policies, or instance profiles. At the same time, the **platform team** owns the EKS cluster and is responsible for installing CAST AI.

This Terraform code separates those two responsibilities:

- The **security team** creates the minimal IAM resources CAST AI requires.
- The **platform team** validates those IAM resources, registers the cluster with CAST AI, and installs the CAST AI components through Helm.

Neither team needs permissions that belong to the other.

## Repository structure

```
terraform/
├── security-team/                # Creates IAM resources
├── platform-team/                # Validates IAM and installs CAST AI
├── modules/castai-platform/      # Reusable module used by platform-team
└── examples/eks-cluster-test/    # Optional internal test cluster, not for customers
```

| Directory | What it does | Who uses it |
|---|---|---|
| `security-team/` | Creates AWS IAM roles, policies, instance profiles, and EKS access entries required by CAST AI | Security team |
| `platform-team/` | Validates the IAM resources, registers the cluster with CAST AI, and installs CAST AI Helm charts | Platform team |
| `modules/castai-platform/` | Reusable Terraform module that platform-team calls. Encapsulates validation, registration, and Helm installation | Platform team (indirectly) |
| `examples/eks-cluster-test/` | Optional example for spinning up an internal test EKS cluster. **Not for customer production clusters** | CAST AI internal / evaluation only |

> **Assumption**: you already have an EKS cluster. This Terraform does not create one. See `examples/eks-cluster-test/` only if you need to spin up a throwaway cluster for internal testing.

## Architecture overview

```
                 ┌─────────────────────────────────────┐
                 │         CAST AI SaaS                │
                 │  (console.cast.ai / API)            │
                 └──────────────┬──────────────────────┘
                                │
                                │ assumes role
                                │ (cross-account trust)
                                ▼
          ┌───────────────────────────────────────────────┐
          │            Customer AWS account                 │
          │                                               │
          │  ┌───────────────────────────────────────┐    │
          │  │  castai-role                          │    │
          │  │  (trusted by CAST AI principal)       │    │
          │  │                                       │    │
          │  │  ┌─────────────┐  ┌───────────────┐   │    │
          │  │  │  policy     │  │  inline       │   │    │
          │  │  │  (arn)      │  │  policy       │   │    │
          │  │  └─────────────┘  └───────────────┘   │    │
          │  └───────────────────────────────────────┘    │
          │                                               │
          │  ┌───────────────────────────────────────┐    │
          │  │  castai-node-role                     │    │
          │  │                                       │    │
          │  │  ┌─────────────────────────────────┐  │    │
          │  │  │  instance profile               │  │    │
          │  │  │  (attached to new EC2 nodes)    │  │    │
          │  │  └─────────────────────────────────┘  │    │
          │  └───────────────────────────────────────┘    │
          │                                               │
          │  ┌───────────────────────────────────────┐    │
          │  │  Existing EKS cluster                 │    │
          │  │                                       │    │
          │  │  namespace: castai-agent              │    │
          │  │  ┌───────┐ ┌───────┐ ┌───────────┐   │    │
          │  │  │ agent │ │ agent │ │ other     │   │    │
          │  │  │ pod   │ │ pod   │ │ workloads │   │    │
          │  │  └───────┘ └───────┘ └───────────┘   │    │
          │  └───────────────────────────────────────┘    │
          └───────────────────────────────────────────────┘
```

- CAST AI SaaS assumes `castai-role` in your AWS account.
- That role has the managed policy and inline policy needed to manage EC2, EKS, and related resources.
- `castai-node-role` and its instance profile are used for nodes CAST AI creates or manages.
- CAST AI pods run inside the `castai-agent` namespace in your existing EKS cluster.

## Onboarding flow

```
┌────────────────────┐          ┌────────────────────┐          ┌────────────────────┐
│   Platform team    │          │   Security team    │          │   CAST AI SaaS     │
└────────┬───────────┘          └────────┬───────────┘          └────────┬───────────┘
         │                               │                               │
    1    │  Run discovery script         │                               │
         │  ──────────────────►          │                               │
         │                               │                               │
         │  Capture:                     │                               │
         │  - CASTAI_CLUSTER_ID          │                               │
         │  - CASTAI_AWS_PRINCIPAL_ARN   │                               │
         │                               │                               │
    2    │  Hand off details             │                               │
         │  ─────────────────────────────►                               │
         │                               │                               │
    3    │                               │  Run security-team Terraform  │
         │                               │  ──────────────────►          │
         │                               │                               │
         │                               │  Outputs:                     │
         │  IAM outputs ◄─────────────────  - castai_role_name           │
         │                               │  - castai_policy_arn          │
         │                               │  - castai_node_role_name      │
         │                               │  - castai_instance_profile    │
         │                               │                               │
    4    │  Run platform-team Terraform  │                               │
         │  (validates IAM, registers    │                               │
         │   cluster, installs Helm)     │                               │
         │  ────────────────────────────────────────────────────────────►│
         │                               │                               │
    5    │  Verify in CAST AI console    │                               │
         │                               │                               │
```

## How each module works

### `security-team/`

This root module creates the AWS IAM resources CAST AI needs. It is run by the security team using credentials that can create IAM.

Resources it creates:

| Resource | Purpose |
|---|---|
| `castai-role` | The cross-account role CAST AI SaaS assumes in your AWS account |
| `castai-policy` (managed policy) | Grants CAST AI permissions to manage EC2, EKS, and related resources |
| Inline policy on `castai-role` | Additional scoped permissions required by CAST AI |
| `castai-node-role` | IAM role attached to EC2 instances that CAST AI creates or manages |
| Instance profile | Allows EC2 instances to assume `castai-node-role` |
| EKS access entry | Grants CAST AI controlled access to your EKS cluster |

Inputs include the `CASTAI_AWS_PRINCIPAL_ARN` from the discovery step so the trust relationship is scoped to CAST AI only.

### `platform-team/` and `modules/castai-platform/`

The `platform-team/` root module is a thin wrapper that calls `modules/castai-platform/`. It is run by the platform team using credentials that can read IAM and modify the EKS cluster, but not create IAM resources.

The reusable module performs three tasks:

1. **Validate IAM** — reads the IAM role, policy, and instance profile created by the security team to confirm they exist and are configured as expected.
2. **Register cluster** — sends the cluster details and IAM role to CAST AI SaaS so the cluster appears in the CAST AI console.
3. **Install Helm charts** — deploys the CAST AI agent and related components into the `castai-agent` namespace in the existing EKS cluster.

## Security boundary

| Action | Security team | Platform team |
|---|---|---|
| Create IAM roles/policies | ✅ | ❌ |
| Create instance profile | ✅ | ❌ |
| Create EKS access entry | ✅ | ❌ |
| Validate IAM | ✅ | ✅ (read-only data sources) |
| Register role with CAST AI | ❌ | ✅ |
| Install Helm charts | ❌ | ✅ |

## State separation

The `security-team/` and `platform-team/` root modules should store their Terraform state in **separate backends**. This keeps the security-team state isolated from the platform team and avoids accidental cross-team access.

Example S3 backend keys:

```hcl
# security-team/backend.tf
terraform {
  backend "s3" {
    bucket = "mycompany-terraform-state"
    key    = "castai/security-team/terraform.tfstate"
    region = "us-east-1"
  }
}
```

```hcl
# platform-team/backend.tf
terraform {
  backend "s3" {
    bucket = "mycompany-terraform-state"
    key    = "castai/platform-team/terraform.tfstate"
    region = "us-east-1"
  }
}
```

The platform team does **not** need read access to the security-team state.

## Quick start

1. **Discover**: Platform team runs the discovery script and captures `CASTAI_CLUSTER_ID` and `CASTAI_AWS_PRINCIPAL_ARN`.
2. **Create IAM**: Platform team hands off the discovery values to the security team, which runs `terraform/security-team/` and returns the IAM outputs.
3. **Install CAST AI**: Platform team runs `terraform/platform-team/` using the IAM outputs from step 2.
4. **Verify**: Confirm the cluster is connected in the CAST AI console and that `castai-agent` pods are running in the EKS cluster.

For the full customer-facing guide, see [`ONBOARDING-GUIDE.md`](./ONBOARDING-GUIDE.md).

To spin up a throwaway test cluster for internal evaluation, see [`examples/eks-cluster-test/`](./examples/eks-cluster-test/).

## References

- `../security-team-create-iam.sh` — original IAM creation script
- `../castai-eks-onboarding-customer-managed-iam.sh` — original onboarding script
- `../.kimchi/docs/terraform-two-team-plan.md` — design plan
