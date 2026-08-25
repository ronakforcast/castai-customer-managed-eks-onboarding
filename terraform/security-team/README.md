# Security-team Terraform module

This module is the Terraform port of `security-team-create-iam.sh`. It
creates all IAM resources the security team owns in the CAST AI EKS
customer-managed onboarding flow:

- CAST AI assume role + trust policy (sts:ExternalId = CAST AI cluster ID)
- Customer-managed `CastEKSPolicy-<cluster>` policy
- Inline `castai-user-policy-<cluster>` policy
- EC2 node role + three worker-node managed policies
- IAM instance profile (always equal to the node role name)
- EKS API-mode access entry (when the cluster is in API auth mode)

After apply, the security team hands the nine outputs to the platform
team, who consumes them via `data` sources in `terraform/platform-team`.

## Directory layout

```
terraform/security-team/
|-- README.md                  # this file
|-- versions.tf                # required_version + required_providers
|-- providers.tf               # aws provider with allowed_account_ids guard
|-- variables.tf               # all input variables + validation blocks
|-- locals.tf                  # computed names, ARNs, customer/inline policy JSON
|-- data.tf                    # aws_caller_identity, aws_partition, aws_eks_cluster
|-- iam.tf                     # aws_iam_role / policy / attachments / instance profile
|-- eks.tf                     # aws_eks_access_entry (API mode) + time_sleep
|-- outputs.tf                 # the 9 outputs the platform team consumes
`-- terraform.tfvars.example   # sample tfvars for `production-eu`
```

## Prerequisites

The platform team must first run the discovery script and send the
security team the following four values:

| Value | Source | Example |
|---|---|---|
| `castai_cluster_id` | discovery script output (`CASTAI_CLUSTER_ID`) | `12345678-abcd-...` |
| `castai_aws_principal_arn` | discovery script output (`CASTAI_AWS_PRINCIPAL_ARN`) | `arn:aws:iam::314064072940:user/castai-eks-...` |
| `aws_account_id` | `aws sts get-caller-identity` | `123456789012` |
| `aws_region` | cluster region | `eu-west-1` |

The security team already knows the cluster name and the VPC ID from the
EKS console.

The AWS identity running this Terraform plan must have permission to
create IAM roles, policies, instance profiles, and EKS access entries.

## Usage

```bash
cd terraform/security-team

# Initialise. The module does not commit a backend; configure your own
# (S3 + DynamoDB, Terraform Cloud, etc.) by creating a `backend.tf` file
# before running init.
terraform init

# Plan + apply with the cluster-specific tfvars.
cp terraform.tfvars.example production-eu.tfvars
$EDITOR production-eu.tfvars
terraform plan  -var-file="production-eu.tfvars"
terraform apply -var-file="production-eu.tfvars"
```

## What gets created

This module creates the IAM roles, policies, instance profile, and EKS
access entry exactly as `security-team-create-iam.sh` does. The naming
follows the script's defaults, with optional overrides matching the
script's `CASTAI_ROLE_NAME` and `CASTAI_POLICY_NAME` environment
variables.

| Resource | Name | Notes |
|---|---|---|
| `aws_iam_role.castai` | `castai-eks-<cluster>` (default) | Trust policy has `sts:ExternalId = var.castai_cluster_id` |
| `aws_iam_policy.castai` | `CastEKSPolicy-<cluster>` | Customer-managed PassRole + non-resource perms + RunInstances |
| `aws_iam_role_policy.castai_inline` | `castai-user-policy-<cluster>` | Scoped inline policy with tag + VPC restrictions |
| `aws_iam_role.node` | `cast-<cluster:0:40>-eks-<cluster_id:0:8>` | EC2 trust policy |
| `aws_iam_instance_profile.node` | same as node role | Always equal to `castai_node_role_name` |
| `aws_eks_access_entry.node` | n/a | Only when cluster auth mode is `API` |

## What this module does NOT do

- Does not create any CAST AI Helm releases. That is the platform team's job.
- Does not register the assume role with CAST. The platform team's
  `castai/eks-cluster/castai` module does that, using the outputs here
  as `aws_assume_role_arn`.
- Does not allow overriding the node role name or instance profile
  name. CAST AI resolves the instance profile by exact name; allowing
  overrides here would silently break node provisioning.

## Handoff to the platform team

After `terraform apply`, give the platform team the nine outputs:

```text
castai_role_name             = castai-eks-production-eu
castai_role_arn              = arn:aws:iam::123456789012:role/castai-eks-production-eu
castai_policy_arn            = arn:aws:iam::123456789012:policy/CastEKSPolicy-production-eu
castai_node_role_name        = cast-production-eu-eks-12345678
castai_node_role_arn         = arn:aws:iam::123456789012:role/cast-production-eu-eks-12345678
castai_instance_profile_name = cast-production-eu-eks-12345678
castai_instance_profile_arn  = arn:aws:iam::123456789012:instance-profile/cast-production-eu-eks-12345678
castai_inline_policy_name    = castai-user-policy-production-eu
eks_access_entry_created     = true
```

The four non-ARN values (`castai_role_name`, `castai_policy_arn`,
`castai_node_role_name`, `castai_instance_profile_name`) match the
current `customer-values.env` variables exactly.

## Notes on retry logic

The shell script retries `aws eks create-access-entry` up to 5 times
because the freshly created node role is not always instantly visible
to the EKS control plane. This module reproduces that retry with a
`time_sleep.wait_for_iam_propagation` resource that waits 30 seconds
after `aws_iam_role.node` and `aws_iam_instance_profile.node` settle.
The `aws_eks_access_entry` resource then runs once, on the assumption
that Terraform's provider already retries transient API errors.

If you observe `ResourceNotFoundException` from
`aws_eks_access_entry.node` even with the 30-second wait, increase
`create_duration` in `eks.tf` to `60s` and re-apply.

## Notes on CONFIG_MAP auth mode

If the EKS cluster uses `CONFIG_MAP` authentication mode, the access
entry is not created. The security team should follow the README in the
`docs/` folder to add the node role to the `aws-auth` ConfigMap
manually, mirroring the script's `else` branch.
