# CAST AI EKS onboarding with customer-managed IAM

## Purpose

Use this process when:

- the security/cloud team creates and owns AWS IAM resources;
- the platform operator can administer the EKS cluster but cannot create or modify IAM;
- CAST AI Node Autoscaling, or full Node + Workload Autoscaling, is required.

This procedure uses the official CAST AI Terraform provider and EKS IAM module for the privileged phase, followed by the CAST AI umbrella Helm chart for the cluster phase.

## Important result from testing

Do not run full EKS onboarding with `castctl cluster connect` under a principal that has no IAM-write permission.

With `castctl 0.10.4`, supplying these flags selects resource names but does not make the resources read-only:

- `--eks-castai-role-name`
- `--eks-policy-name`
- `--eks-node-role-name`
- `--eks-instance-profile-name`

In testing, `castctl` found the pre-created CAST role and still called `iam:UpdateAssumeRolePolicy`. AWS denied the request and onboarding stopped. It may perform further IAM reconciliation after that first operation.

The legacy console onboarding script also creates or updates IAM resources. It is not the correct path for a strict no-IAM-write operator.

## Role names

The names do not have to equal `castctl` defaults when Terraform + Helm is used. They must be:

- unique in the AWS account;
- referenced consistently by Terraform;
- scoped per cluster where possible;
- recorded for operational and removal procedures.

Recommended per-cluster convention:

| Resource | Example |
|---|---|
| CAST SaaS assume role | `castai-eks-<cluster-name>` |
| CAST customer-managed policy | `CastEKSPolicy-<cluster-name>` |
| EC2 node role | `cast-<first-40-cluster-name-chars>-eks-<first-8-CAST-cluster-ID-chars>` |
| EC2 instance profile | same exact name as the EC2 node role |

Unlike the CAST role and customer-managed policy, this node role/profile name is required by the legacy workflow. CAST resolves its default instance profile using that convention. A live test with a custom `castai-eks-instance-*` name produced `failed to resolve instance profile`; changing to the required name allowed CAST to provision a node successfully.

Do not reuse one CAST role across unrelated clusters unless the security team has deliberately designed and accepted that wider blast radius.

## Responsibilities

### Security/cloud team

- Runs the CAST AI Terraform and AWS provider with IAM administration permission.
- Registers the exact AWS account, region, and EKS cluster with CAST AI.
- Creates the CAST assume role, CAST policy, EC2 node role, and instance profile.
- Creates the EKS access entry for the EC2 node role when the cluster uses EKS API authentication.
- Registers the assume-role ARN and instance profile with CAST AI.
- Retains the Terraform state and owns future IAM updates/removal.

### Platform/EKS team

- Has Kubernetes administrator permission on only the target cluster.
- Installs the CAST AI umbrella Helm chart.
- Does not require IAM create/update/delete permission.
- Verifies the workloads and the cluster state in the CAST AI console.

## Prerequisites

- An organization-level CAST AI API key.
- Terraform 1.3.2 or newer.
- Helm 3.14 or newer.
- A working kubeconfig for the target EKS cluster.
- EKS cluster name, AWS account ID, region, VPC ID, subnet IDs, cluster security group, and node security group.
- Selected subnets must provide outbound connectivity required by CAST-managed nodes.
- A decision on whether the EKS VPC CNI policy, EBS CSI policy, SSM, IPv6, and Kvisor cloud storage synchronization are required.

Never place the CAST API key or cluster token in source control or a customer guide.

## Phase 1: security team provisions and registers cloud resources

Follow the official [CAST AI EKS GitOps onboarding guide](https://docs.cast.ai/docs/terraform-provider-eks).

The Terraform configuration must use this dependency order:

1. `castai_eks_clusterid` pre-registers this exact EKS cluster.
2. `castai_eks_user_arn` obtains the cluster-specific CAST AWS principal.
3. `castai/eks-role-iam/castai` creates the AWS resources with that principal in the trust policy.
4. `aws_eks_access_entry` authorizes the EC2 node role when EKS authentication mode includes `API`.
5. `castai_eks_cluster` registers the CAST assume-role ARN.
6. `castai_node_configuration` registers routable subnets, security groups, and the instance profile.
7. `castai_node_configuration_default` selects the default node configuration.

Use the official IAM module, currently represented by:

```hcl
module "castai_eks_role_iam" {
  source  = "castai/eks-role-iam/castai"
  version = "~> 2.0"

  aws_account_id     = var.aws_account_id
  aws_cluster_region = var.aws_cluster_region
  aws_cluster_name   = var.aws_cluster_name
  aws_cluster_vpc_id = var.aws_cluster_vpc_id
  castai_user_arn    = castai_eks_user_arn.this.arn

  create_iam_resources_per_cluster = true
}
```

Do not hard-code a CAST cross-account user ARN copied from another cluster. Obtain it from `castai_eks_user_arn` for the newly pre-registered cluster.

Before applying:

```bash
terraform init
terraform plan -out=castai-onboarding.tfplan
```

Review that every AWS resource is for the intended account and cluster, then:

```bash
terraform apply castai-onboarding.tfplan
```

Expected AWS resources include:

- one IAM role assumed by the cluster-specific CAST SaaS principal;
- one customer-managed CAST EKS policy;
- one EC2 node IAM role;
- one EC2 instance profile containing that node role;
- AWS-managed node policies selected by the module;
- one EKS `EC2_LINUX` access entry for the node role when applicable.

The security team gives the platform team the CAST cluster ID and a securely delivered cluster token/API key required for the Helm installation. Install promptly because a newly issued cluster token can expire if no component connects.

## Phase 2: platform team installs CAST components

Confirm the target first:

```bash
aws sts get-caller-identity
kubectl config current-context
kubectl get nodes
```

Add the chart repository:

```bash
helm repo add castai-helm https://castai.github.io/helm-charts
helm repo update
```

For full Node + Workload Autoscaling:

```bash
helm upgrade --install castai castai-helm/castai \
  --namespace castai-agent \
  --create-namespace \
  --set global.castai.apiKey="<SECURE_CAST_CLUSTER_TOKEN_OR_API_KEY>" \
  --set global.castai.provider="eks" \
  --set tags.full=true \
  --wait \
  --timeout 15m
```

For Node Autoscaling without Workload Autoscaling, use only `tags.node-autoscaler=true`. Only one umbrella mode tag should be true.

Prefer a secret manager or CI secret injection over a literal command-line secret, because shell history and process inspection can expose command arguments.

## Validation

Run:

```bash
helm status castai --namespace castai-agent
kubectl get pods --namespace castai-agent
kubectl get deployments,daemonsets,statefulsets --namespace castai-agent
```

Validate all of the following:

- Helm release status is `deployed`.
- The intended umbrella tag is enabled.
- All expected deployments and scheduled daemonset pods are ready.
- The CAST AI console shows the exact AWS account, region, cluster name, and cluster ID.
- CAST cloud credentials contain the intended assume-role ARN and instance profile ARN.
- The default node configuration uses only approved, routable subnets and security groups.
- A controlled provisioning test can launch a CAST-managed node using the pre-created instance profile.
- CloudTrail shows no IAM writes by the platform operator.
- Terraform reports no unexpected drift after onboarding.

## What not to do

- Do not copy a cluster ID or CAST AWS principal from an existing CAST cluster.
- Do not run a generic account-wide cleanup command.
- Do not run `castctl cluster disconnect` for a Terraform-managed cluster; it does not coordinate with Terraform state.
- Do not assume the role-name flags tell `castctl` to skip IAM reconciliation.
- Do not rely on `castctl --dry-run` as a security boundary without validating the exact version in a disposable environment. During this investigation, `castctl 0.10.4` unexpectedly made changes during a dry-run test.
- Do not use the mutable legacy download-and-execute script when a controlled, reviewable GitOps process is required.

## Removal

For a Terraform-managed installation:

1. Disable automation and confirm how CAST-managed nodes will be handled.
2. Remove the Helm release through the owning deployment workflow.
3. Let the security team review `terraform plan -destroy`.
4. Destroy only the Terraform state for this cluster.
5. Confirm no shared IAM resource or other CAST cluster is referenced before deletion.

Do not use `castctl cluster disconnect` for this workflow.

## Tested outcome

Test environment:

- EKS cluster: `eks-30801-rp`
- AWS region: `eu-central-1`
- `castctl`: `0.10.4`
- umbrella chart: `castai-0.43.122`

Observed result:

- restricted `castctl cluster connect` failed on `iam:UpdateAssumeRolePolicy`, as expected;
- pre- and post-test fingerprints of the pre-created IAM role, policy, node role, instance profile, attachments, and EKS access entry were identical;
- the official Terraform registration and node configuration completed without changing the existing IAM resources;
- the full umbrella chart was deployed and its expected Kubernetes workloads became ready.
