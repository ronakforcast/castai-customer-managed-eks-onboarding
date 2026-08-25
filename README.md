# Customer runbook: onboard EKS to CAST AI with pre-created IAM

Use this guide when the engineer onboarding the EKS cluster is not allowed to create or modify AWS IAM resources.

There are two participants:

- **Platform team:** has Kubernetes administrator access and runs the supplied onboarding scripts.
- **AWS security team:** creates and owns the IAM roles, policy, instance profile and EKS node access entry.

Complete the steps in the order shown. Do not begin full onboarding until every security-team verification passes.

## Terraform alternative

A Terraform implementation is available in [`terraform/`](./terraform). It is designed for customers who already have an EKS cluster and prefer Terraform over shell scripts for IAM and CAST AI component installation. See [`terraform/ONBOARDING-GUIDE.md`](./terraform/ONBOARDING-GUIDE.md) for the step-by-step guide.

## Package contents

Keep all these files in the same directory:

- `run-customer-managed-iam-onboarding.sh`
- `connect-and-enable-castai-customer-managed-iam.sh`
- `castai-eks-onboarding-customer-managed-iam.sh`
- `security-team-create-iam.sh`
- `customer-values.env.example`
- `SHA256SUMS`
- `SIMPLE-README.md` (short guide with AWS Console/UI JSON)
- `ONBOARDING-PROCESS-DIAGRAM.md`

Verify the package before continuing:

```bash
shasum -a 256 -c SHA256SUMS
```

Linux systems without `shasum` can use:

```bash
sha256sum -c SHA256SUMS
```

All four scripts must report `OK`.

---

## Step 1 — Platform team: collect the CAST tokens

1. Sign in to the CAST AI console.
2. Start connecting the new EKS cluster.
3. Select the **legacy onboarding command**.
4. Copy the command, but do not execute it.
5. Locate these two assignments in the command:

```text
CASTAI_API_TOKEN=...
CREDENTIALS_SCRIPT_API_TOKEN=...
```

Treat both values as secrets. Do not email them, commit them to Git, or include them in a support ticket.

## Step 2 — Platform team: create the local configuration

Copy the template:

```bash
cp customer-values.env.example customer-values.env
chmod 600 customer-values.env
```

Edit `customer-values.env`. For the discovery phase, populate only:

```bash
export CASTAI_API_TOKEN="<value-from-CAST-command>"
export CREDENTIALS_SCRIPT_API_TOKEN="<value-from-CAST-command>"
export CASTAI_API_URL="https://api.cast.ai"

export EXPECTED_AWS_ACCOUNT_ID="<12-digit-customer-AWS-account>"
export EXPECTED_EKS_CLUSTER_NAME="<exact-EKS-cluster-name>"
export EXPECTED_AWS_REGION="<EKS-region>"
```

Do not populate role names yet.

Load the configuration:

```bash
source customer-values.env
```

Verify the AWS and Kubernetes targets:

```bash
aws sts get-caller-identity
kubectl config current-context
kubectl get nodes
```

Stop if the account, cluster or region is not the intended target.

## Step 3 — Platform team: run discovery only

```bash
export CUSTOMER_IAM_DISCOVERY_ONLY=true
./run-customer-managed-iam-onboarding.sh
```

This phase:

- installs or reuses the CAST read-only agent;
- creates or resolves the new CAST cluster record;
- does not perform EKS IAM onboarding;
- does not install full CAST automation;
- prints two non-secret identifiers.

Save the output:

```text
CASTAI_CLUSTER_ID=<new-cluster-UUID>
CASTAI_AWS_PRINCIPAL_ARN=<cluster-specific-CAST-AWS-user-ARN>
```

Send these two values, plus the AWS account, EKS cluster name, region and VPC ID, to the AWS security team.

Do not use an ID or CAST principal from another cluster.

---

## Step 4 — Security team: choose the exact resource names

Use one set of resources per EKS cluster. The recommended names are:

| Resource | Required name |
|---|---|
| CAST SaaS assume role | `castai-eks-<EKS_CLUSTER_NAME>` |
| Customer-managed CAST policy | `CastEKSPolicy-<EKS_CLUSTER_NAME>` |
| EC2 node role | `cast-<first-40-chars-of-EKS_CLUSTER_NAME>-eks-<first-8-chars-of-CASTAI_CLUSTER_ID>` |
| EC2 instance profile | same exact name as the EC2 node role |

Example for a cluster named `production-eu`:

```text
CAST role:       castai-eks-production-eu
CAST policy:     CastEKSPolicy-production-eu
Node role:       cast-production-eu-eks-12345678
Instance profile: cast-production-eu-eks-12345678
```

The CAST role and policy may be customized if the same values are handed off. The node role and instance profile may not: CAST resolves its default instance profile using the exact convention above. Live testing confirmed that a custom node profile produced `failed to resolve instance profile`, while the required name allowed CAST to provision a node.

## Step 5 — Security team: create the IAM resources with AWS CLI

Terraform is not required. Review `security-team-create-iam.sh`, then export the six cluster-specific values and execute it using security-team AWS credentials:

```bash
export AWS_ACCOUNT_ID="<AWS_ACCOUNT_ID>"
export AWS_REGION="<AWS_REGION>"
export EKS_CLUSTER_NAME="<EKS_CLUSTER_NAME>"
export EKS_VPC_ID="<EKS_VPC_ID>"
export CASTAI_CLUSTER_ID="<CASTAI_CLUSTER_ID>"
export CASTAI_AWS_PRINCIPAL_ARN="<CASTAI_AWS_PRINCIPAL_ARN>"

./security-team-create-iam.sh
```

This is the only supplied script that creates IAM resources. It must be run by the security team, not by the restricted platform operator. It creates the two roles, customer policy, inline scoped policy, instance profile, managed-policy attachments and—when EKS API authentication is enabled—the `EC2_LINUX` access entry.

Expected IAM names:

```text
castai-eks-<EKS_CLUSTER_NAME>
CastEKSPolicy-<EKS_CLUSTER_NAME>
cast-<first-40-chars-of-EKS_CLUSTER_NAME>-eks-<first-8-chars-of-CASTAI_CLUSTER_ID>
```

The node role and instance profile use the same final name.

## Step 6 — Security team: inspect the external-ID trust

The AWS CLI script creates the CAST trust with the discovered CAST principal and `sts:ExternalId` equal to the discovered cluster ID. Confirm both values belong to this cluster; never copy them from another cluster.

## Step 7 — Security team: verify the IAM resources

The CAST role must have:

- `AmazonEC2ReadOnlyAccess`
- `IAMReadOnlyAccess`
- `CastEKSPolicy-<EKS_CLUSTER_NAME>`
- the module-generated cluster/VPC-scoped inline policy

The EC2 node role must:

- trust `ec2.amazonaws.com`;
- have `AmazonEKSWorkerNodePolicy`;
- have `AmazonEC2ContainerRegistryReadOnly`;
- have the CNI policy selected for the cluster.

The instance profile must contain the intended node role. Add customer workload permissions such as S3, KMS, EBS CSI or SSM only when approved and required.

## Step 8 — Security team: authorize the node role in EKS

Check the authentication mode:

```bash
aws eks describe-cluster \
  --name "<EKS_CLUSTER_NAME>" \
  --region "<AWS_REGION>" \
  --query 'cluster.accessConfig.authenticationMode' \
  --output text
```

If the result contains `API`, create an EKS access entry:

```bash
aws eks create-access-entry \
  --cluster-name "<EKS_CLUSTER_NAME>" \
  --region "<AWS_REGION>" \
  --principal-arn "arn:aws:iam::<AWS_ACCOUNT_ID>:role/<CASTAI_NODE_ROLE_NAME>" \
  --type EC2_LINUX
```

IAM propagation can briefly cause `InvalidParameterException: The specified principalArn is invalid`. Wait and retry the same operation; `security-team-create-iam.sh` does this automatically with a bounded retry.

Do not associate `AmazonEKSClusterAdminPolicy` with the node role. The `EC2_LINUX` entry provides node authentication.

For a cluster using only `CONFIG_MAP`, add the node-role ARN to `aws-auth` with:

```yaml
groups:
  - system:bootstrappers
  - system:nodes
rolearn: arn:aws:iam::<AWS_ACCOUNT_ID>:role/<CASTAI_NODE_ROLE_NAME>
username: system:node:{{EC2PrivateDNSName}}
```

## Step 9 — Security team: verify and hand off

Verify every object before handing it to the platform team:

```bash
aws iam get-role --role-name "castai-eks-<EKS_CLUSTER_NAME>"

aws iam get-policy \
  --policy-arn "arn:aws:iam::<AWS_ACCOUNT_ID>:policy/CastEKSPolicy-<EKS_CLUSTER_NAME>"

aws iam get-role --role-name "<CASTAI_NODE_ROLE_NAME>"

aws iam get-instance-profile \
  --instance-profile-name "<CASTAI_NODE_ROLE_NAME>"
```

For API-authentication clusters:

```bash
aws eks describe-access-entry \
  --cluster-name "<EKS_CLUSTER_NAME>" \
  --region "<AWS_REGION>" \
  --principal-arn "arn:aws:iam::<AWS_ACCOUNT_ID>:role/<CASTAI_NODE_ROLE_NAME>"
```

Give the platform team these exact values:

```text
CASTAI_ROLE_NAME=
CASTAI_POLICY_ARN=
CASTAI_NODE_ROLE_NAME=
CASTAI_INSTANCE_PROFILE_NAME=
```

## Step 10 — Platform team: add the IAM values

Add the security-team values to `customer-values.env`:

```bash
export CASTAI_ROLE_NAME="castai-eks-<EKS_CLUSTER_NAME>"
export CASTAI_POLICY_ARN="arn:aws:iam::<AWS_ACCOUNT_ID>:policy/CastEKSPolicy-<EKS_CLUSTER_NAME>"
export CASTAI_NODE_ROLE_NAME="cast-<first-40-chars-of-EKS_CLUSTER_NAME>-eks-<first-8-chars-of-CASTAI_CLUSTER_ID>"
export CASTAI_INSTANCE_PROFILE_NAME="$CASTAI_NODE_ROLE_NAME"
```

Select features:

```bash
export INSTALL_AUTOSCALER=true
export INSTALL_WORKLOAD_AUTOSCALER=true
export INSTALL_POD_MUTATOR=true
export INSTALL_SECURITY_AGENT=true
```

Reload:

```bash
source customer-values.env
```

## Step 11 — Platform team: run full onboarding

```bash
export CUSTOMER_IAM_DISCOVERY_ONLY=false
./run-customer-managed-iam-onboarding.sh
```

The script will:

1. verify its pinned checksums;
2. verify the AWS account and Kubernetes context;
3. obtain the generated CAST credentials wrapper;
4. refuse to execute CAST's remote EKS script;
5. route execution to the bundled IAM-safe EKS script;
6. validate all pre-created IAM resources with read-only calls;
7. stop if any role, policy, trust, attachment, profile membership or EKS access entry is incorrect;
8. create or reuse the CAST node security group in the cluster VPC;
9. register the pre-created CAST role ARN;
10. install the selected CAST components.

The operator does not need IAM create, update, attach, detach or delete permissions.

## Step 12 — Platform team: validate onboarding

```bash
helm status castai --namespace castai-agent

kubectl rollout status deployment/castai-agent \
  --namespace castai-agent \
  --timeout=300s

kubectl get deployments,daemonsets \
  --namespace castai-agent
```

Confirm in the CAST console:

- cluster ID matches the discovery output;
- AWS account, EKS name and region are correct;
- assume-role ARN is the security-team CAST role;
- instance profile is the security-team instance profile;
- cluster components show connected;
- Node Autoscaler and Workload Autoscaler show the intended state.

For audited environments:

1. compare role trusts, policies, attachments and profile membership before and after;
2. review CloudTrail for the platform operator;
3. confirm the operator made no successful IAM mutation.

## Expected messages

An operator without `iam:SimulatePrincipalPolicy` may see:

```text
Caller lacks iam:SimulatePrincipalPolicy permission. Skipping permission preflight checks.
```

The script continues with direct read-only validation.

On a repeat run, the upstream security-group helper may report:

```text
InvalidPermission.Duplicate
```

This means the ingress rule already exists. The helper treats it as non-fatal and continues.

## Unsupported options

This package fails closed when either feature is requested:

- AI Optimizer storage onboarding
- OMNI

Those features execute additional IAM-mutating or remote onboarding logic and require a separate security review.

## Security and maintenance

- Never reuse the CAST principal or cluster ID from another cluster.
- Never store CAST tokens in Git.
- Rotate tokens if they appear in shell history, chat, tickets or shared files.
- Do not edit the two pinned scripts.
- If a checksum fails, stop and obtain a newly reviewed package.
- This package is a controlled custom fork, not an official CAST AI interface.
- Before accepting a newer CAST script, review the upstream diff and rerun the IAM-denied integration test.
