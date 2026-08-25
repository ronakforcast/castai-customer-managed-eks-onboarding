# Platform team — CAST AI EKS onboarding

This root module installs CAST AI components into an existing EKS cluster using **pre-created IAM resources**. It performs read-only IAM validation and does not create, modify, attach, or delete any AWS IAM resources.

## What this module does

- Validates the active AWS account and EKS cluster.
- Validates the pre-created CAST AI IAM role, policies, node role, instance profile, and EKS access entry using Terraform data sources only.
- Registers the customer-managed assume role with CAST AI.
- Installs CAST AI components via Helm.

## What this module does NOT do

- Create IAM roles, policies, or instance profiles.
- Create EKS access entries.
- Modify `aws-auth` ConfigMap.

## Prerequisites

1. EKS cluster exists.
2. Discovery phase completed (`CASTAI_CLUSTER_ID` + `CASTAI_AWS_PRINCIPAL_ARN` known).
3. Security team has run `terraform/security-team` and provided the four IAM values.
4. AWS credentials with NO IAM write permissions.
5. kubectl access to the cluster.

## Usage

Copy `terraform.tfvars.example` to `terraform.tfvars`, fill in your values, then run:

```bash
cd terraform/platform-team
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars
terraform init
terraform plan
terraform apply
```

## Inputs

See `variables.tf` for the full list. Key inputs:

| Name | Description |
|---|---|
| `castai_api_token` | CAST AI API token |
| `castai_cluster_id` | From discovery phase |
| `castai_aws_principal_arn` | From discovery phase |
| `castai_role_name` | From security-team output |
| `castai_policy_arn` | From security-team output |
| `castai_node_role_name` | From security-team output |
| `castai_instance_profile_name` | From security-team output |

## Outputs

| Name | Description |
|---|---|
| `castai_role_arn` | CAST AI assume role ARN |
| `castai_node_role_arn` | EC2 node role ARN |
| `castai_instance_profile_arn` | Instance profile ARN |
| `umbrella_release_name` | Helm release name when using umbrella mode |
| `individual_release_names` | Helm release names when using individual mode |
