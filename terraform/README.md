# CAST AI EKS onboarding — two-team Terraform

This directory contains a Terraform implementation of the customer-managed IAM onboarding workflow for CAST AI on EKS. It separates AWS IAM ownership from CAST AI component installation so that a platform team with no IAM write permissions can still onboard a cluster.

## Structure

```
terraform/
├── security-team/                # Creates IAM resources
├── platform-team/                # Validates IAM and installs CAST AI
├── modules/castai-platform/      # Reusable platform module
└── examples/eks-cluster-test/    # Optional internal example for creating a test cluster
```

> **Assumption**: the customer already has an EKS cluster. This Terraform does not create one. See `examples/eks-cluster-test/` only if you need to spin up a throwaway cluster for internal testing.

## Workflow

### 0. Existing cluster details (platform team)

Before starting, gather:

- AWS account ID and region
- EKS cluster name
- VPC ID
- Private subnet IDs
- EKS cluster security group ID

### 1. Discovery (platform team)

Run the existing discovery shell script:

```bash
export CUSTOMER_IAM_DISCOVERY_ONLY=true
./run-customer-managed-iam-onboarding.sh
```

Save these two outputs:

- `CASTAI_CLUSTER_ID`
- `CASTAI_AWS_PRINCIPAL_ARN`

### 2. Create IAM (security team)

```bash
cd terraform/security-team
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars
terraform init
terraform plan
terraform apply
```

Save these four outputs:

- `castai_role_name`
- `castai_policy_arn`
- `castai_node_role_name`
- `castai_instance_profile_name`

### 3. Install CAST AI (platform team)

```bash
cd terraform/platform-team
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars with the values from step 2
terraform init
terraform plan
terraform apply
```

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

Each root module should use its own Terraform backend (e.g., separate S3 keys or separate buckets). The platform team does **not** need read access to the security-team state.

## Getting started

See [`ONBOARDING-GUIDE.md`](./ONBOARDING-GUIDE.md) for the full customer-facing step-by-step guide.

## References

- `../security-team-create-iam.sh` — original IAM creation script
- `../castai-eks-onboarding-customer-managed-iam.sh` — original onboarding script
- `../.kimchi/docs/terraform-two-team-plan.md` — design plan
