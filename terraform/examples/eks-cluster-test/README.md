# Internal EKS cluster test example

> This directory is an internal/testing example. It is NOT part of the customer onboarding flow.

This root module creates a minimal EKS cluster for testing the CAST AI customer-managed IAM onboarding flow.

## Usage

```bash
cd terraform/examples/eks-cluster-test
terraform init
terraform plan
terraform apply
```

## Outputs

Use these outputs to fill in `../../security-team/terraform.tfvars` and `../../platform-team/terraform.tfvars`.
