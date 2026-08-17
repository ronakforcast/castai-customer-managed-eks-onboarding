# Simple CAST AI customer onboarding

Use this guide when the platform engineer cannot create or change AWS IAM resources.

Two teams are involved:

- **Platform team:** has Kubernetes access and runs the onboarding scripts.
- **Security team:** creates the required AWS IAM resources.

Keep every file in this directory together. If anything below fails, stop instead of continuing.

## 1. Platform team: discover the cluster details

In the CAST AI console, start connecting the EKS cluster and copy the **legacy onboarding command**. Do not run it. Copy these two secret values from it:

```text
CASTAI_API_TOKEN
CREDENTIALS_SCRIPT_API_TOKEN
```

Create your configuration:

```bash
cp customer-values.env.example customer-values.env
chmod 600 customer-values.env
```

Edit `customer-values.env` and fill in the two tokens plus:

```bash
export EXPECTED_AWS_ACCOUNT_ID="<12-digit-account-id>"
export EXPECTED_EKS_CLUSTER_NAME="<cluster-name>"
export EXPECTED_AWS_REGION="<region>"
```

Check that AWS and Kubernetes point to the correct cluster:

```bash
source customer-values.env
aws sts get-caller-identity
kubectl config current-context
kubectl get nodes
```

Run discovery:

```bash
export CUSTOMER_IAM_DISCOVERY_ONLY=true
./run-customer-managed-iam-onboarding.sh
```

Send the security team:

- `CASTAI_CLUSTER_ID` from the output
- `CASTAI_AWS_PRINCIPAL_ARN` from the output
- AWS account ID
- EKS cluster name
- AWS region
- VPC ID

The cluster ID and CAST principal must belong to this cluster. Do not reuse values from another cluster.

## 2. Security team: create IAM resources

Choose **one** method:

- **AWS Console/UI:** use the expandable instructions below.
- **AWS CLI:** review `security-team-create-iam.sh`, then run:

```bash
export AWS_ACCOUNT_ID="<account-id>"
export AWS_REGION="<region>"
export EKS_CLUSTER_NAME="<cluster-name>"
export EKS_VPC_ID="<vpc-id>"
export CASTAI_CLUSTER_ID="<value-from-discovery>"
export CASTAI_AWS_PRINCIPAL_ARN="<value-from-discovery>"

./security-team-create-iam.sh
```

Do not use both methods for the same cluster.

<details>
<summary><strong>AWS Console/UI instructions</strong></summary>

Replace these placeholders everywhere:

```text
<AWS_ACCOUNT_ID>
<AWS_REGION>
<EKS_CLUSTER_NAME>
<EKS_VPC_ID>
<CASTAI_CLUSTER_ID>
<CASTAI_AWS_PRINCIPAL_ARN>
```

Calculate this one required name after discovery:

```text
<CASTAI_NODE_ROLE_NAME> = cast-<first 40 characters of EKS cluster name>-eks-<first 8 characters of CAST cluster ID>
```

Example: cluster `production-eu` and CAST ID `12345678-abcd-...` use `cast-production-eu-eks-12345678`. The role and instance profile must both use this exact name; CAST uses it to resolve the default profile.

### A. Create the CAST AI policy

Go to **IAM → Policies → Create policy → JSON**. Paste this and name it `CastEKSPolicy-<EKS_CLUSTER_NAME>`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "PassRoleEC2",
      "Effect": "Allow",
      "Action": "iam:PassRole",
      "Resource": "arn:aws:iam::*:role/*",
      "Condition": {"StringEquals": {"iam:PassedToService": "ec2.amazonaws.com"}}
    },
    {
      "Sid": "PassRoleEKS",
      "Effect": "Allow",
      "Action": "iam:PassRole",
      "Resource": "arn:aws:iam::*:role/*",
      "Condition": {"StringEquals": {"iam:PassedToService": "eks.amazonaws.com"}}
    },
    {
      "Sid": "NonResourcePermissions",
      "Effect": "Allow",
      "Action": [
        "iam:CreateServiceLinkedRole",
        "ec2:CreateTags",
        "ec2:DeleteKeyPair",
        "ec2:DescribeCapacityReservations",
        "ec2:ImportKeyPair"
      ],
      "Resource": "*"
    },
    {
      "Sid": "RunInstancesPermissions",
      "Effect": "Allow",
      "Action": "ec2:RunInstances",
      "Resource": [
        "arn:aws:ec2:*:<AWS_ACCOUNT_ID>:capacity-reservation/*",
        "arn:aws:ec2:*:<AWS_ACCOUNT_ID>:key-pair/*",
        "arn:aws:ec2:*:<AWS_ACCOUNT_ID>:network-interface/*",
        "arn:aws:ec2:*:<AWS_ACCOUNT_ID>:security-group/*",
        "arn:aws:ec2:*:<AWS_ACCOUNT_ID>:volume/*",
        "arn:aws:ec2:*::image/*"
      ]
    }
  ]
}
```

### B. Create the CAST AI role

Go to **IAM → Roles → Create role → Custom trust policy**. Paste:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {"AWS": "<CASTAI_AWS_PRINCIPAL_ARN>"},
      "Action": "sts:AssumeRole",
      "Condition": {"StringEquals": {"sts:ExternalId": "<CASTAI_CLUSTER_ID>"}}
    }
  ]
}
```

Name it `castai-eks-<EKS_CLUSTER_NAME>` and attach:

- `CastEKSPolicy-<EKS_CLUSTER_NAME>`
- `AmazonEC2ReadOnlyAccess`
- `IAMReadOnlyAccess`

### C. Add the scoped inline policy

Open role `castai-eks-<EKS_CLUSTER_NAME>`, then select **Add permissions → Create inline policy → JSON**. Paste:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "RunInstancesTagRestriction",
      "Effect": "Allow",
      "Action": "ec2:RunInstances",
      "Resource": "arn:aws:ec2:<AWS_REGION>:<AWS_ACCOUNT_ID>:instance/*",
      "Condition": {"StringEquals": {"aws:RequestTag/kubernetes.io/cluster/<EKS_CLUSTER_NAME>": "owned"}}
    },
    {
      "Sid": "RunInstancesVpcRestriction",
      "Effect": "Allow",
      "Action": "ec2:RunInstances",
      "Resource": "arn:aws:ec2:<AWS_REGION>:<AWS_ACCOUNT_ID>:subnet/*",
      "Condition": {"StringEquals": {"ec2:Vpc": "arn:aws:ec2:<AWS_REGION>:<AWS_ACCOUNT_ID>:vpc/<EKS_VPC_ID>"}}
    },
    {
      "Sid": "InstanceActionsTagRestriction",
      "Effect": "Allow",
      "Action": ["ec2:TerminateInstances", "ec2:StartInstances", "ec2:StopInstances", "ec2:CreateTags"],
      "Resource": "arn:aws:ec2:<AWS_REGION>:<AWS_ACCOUNT_ID>:instance/*",
      "Condition": {"StringEquals": {"ec2:ResourceTag/kubernetes.io/cluster/<EKS_CLUSTER_NAME>": ["owned", "shared"]}}
    },
    {
      "Sid": "AutoscalingActionsTagRestriction",
      "Effect": "Allow",
      "Action": [
        "autoscaling:UpdateAutoScalingGroup",
        "autoscaling:CreateAutoScalingGroup",
        "autoscaling:DeleteAutoScalingGroup",
        "autoscaling:SuspendProcesses",
        "autoscaling:ResumeProcesses",
        "autoscaling:TerminateInstanceInAutoScalingGroup"
      ],
      "Resource": "arn:aws:autoscaling:<AWS_REGION>:<AWS_ACCOUNT_ID>:autoScalingGroup:*:autoScalingGroupName/*",
      "Condition": {"StringEquals": {"autoscaling:ResourceTag/kubernetes.io/cluster/<EKS_CLUSTER_NAME>": ["owned", "shared"]}}
    },
    {
      "Sid": "EKS",
      "Effect": "Allow",
      "Action": ["eks:Describe*", "eks:List*", "eks:TagResource", "eks:UntagResource", "eks:CreateNodegroup", "eks:DeleteNodegroup"],
      "Resource": [
        "arn:aws:eks:<AWS_REGION>:<AWS_ACCOUNT_ID>:cluster/<EKS_CLUSTER_NAME>",
        "arn:aws:eks:<AWS_REGION>:<AWS_ACCOUNT_ID>:nodegroup/<EKS_CLUSTER_NAME>/*/*"
      ]
    },
    {
      "Sid": "CreateLaunchTemplateWithTag",
      "Effect": "Allow",
      "Action": "ec2:CreateLaunchTemplate",
      "Resource": "*",
      "Condition": {"StringEquals": {"aws:RequestTag/kubernetes.io/cluster/<EKS_CLUSTER_NAME>": "owned"}}
    },
    {
      "Sid": "ManageLaunchTemplatesAndCreateNodeGroupWithLaunchTemplate",
      "Effect": "Allow",
      "Action": ["ec2:DescribeLaunchTemplates", "ec2:DeleteLaunchTemplate", "ec2:CreateLaunchTemplateVersion", "ec2:DescribeLaunchTemplateVersions"],
      "Resource": "*",
      "Condition": {"StringEquals": {"aws:ResourceTag/kubernetes.io/cluster/<EKS_CLUSTER_NAME>": "owned"}}
    },
    {
      "Sid": "RunInstancesForEKSNodegroups",
      "Effect": "Allow",
      "Action": "ec2:RunInstances",
      "Resource": "arn:aws:ec2:*:*:launch-template/*",
      "Condition": {"StringEquals": {"aws:ResourceTag/kubernetes.io/cluster/<EKS_CLUSTER_NAME>": "owned"}}
    }
  ]
}
```

Name it `castai-user-policy-<EKS_CLUSTER_NAME>`.

### D. Create the EC2 node role and instance profile

Go to **IAM → Roles → Create role → AWS service → EC2**. Attach:

- `AmazonEKSWorkerNodePolicy`
- `AmazonEC2ContainerRegistryReadOnly`
- `AmazonEKS_CNI_Policy`

Name the role `<CASTAI_NODE_ROLE_NAME>`. Its trust policy must be:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {"Service": "ec2.amazonaws.com"},
      "Action": "sts:AssumeRole"
    }
  ]
}
```

Verify that AWS created an instance profile with the exact same `<CASTAI_NODE_ROLE_NAME>` containing this node role.

### E. Add EKS node access

Go to **EKS → Clusters → `<EKS_CLUSTER_NAME>` → Access → Create access entry**.

- Principal: `arn:aws:iam::<AWS_ACCOUNT_ID>:role/<CASTAI_NODE_ROLE_NAME>`
- Type: `EC2_LINUX`
- Do not attach `AmazonEKSClusterAdminPolicy`.

If AWS says the principal ARN is invalid immediately after role creation, wait a few seconds and retry. This is IAM propagation; the CLI script retries automatically.

For a `CONFIG_MAP`-only cluster, add the node role to `aws-auth` as described in the full [README.md](README.md).

</details>

The security team must verify the created roles, policy, instance profile, trust relationship, and EKS node access. Then give the platform team these exact values:

```text
CASTAI_ROLE_NAME=
CASTAI_POLICY_ARN=
CASTAI_NODE_ROLE_NAME=
CASTAI_INSTANCE_PROFILE_NAME=
```

## 3. Platform team: finish onboarding

Add the four values from the security team to `customer-values.env`. Choose which optional features to install:

```bash
export INSTALL_AUTOSCALER=true
export INSTALL_WORKLOAD_AUTOSCALER=true
export INSTALL_POD_MUTATOR=true
export INSTALL_SECURITY_AGENT=true
```

Run full onboarding:

```bash
source customer-values.env
export CUSTOMER_IAM_DISCOVERY_ONLY=false
./run-customer-managed-iam-onboarding.sh
```

Validate the installation:

```bash
helm status castai --namespace castai-agent
kubectl rollout status deployment/castai-agent --namespace castai-agent --timeout=300s
kubectl get deployments,daemonsets --namespace castai-agent
```

Finally, check in the CAST AI console that the cluster is connected and its account, region, role, instance profile, and enabled features are correct.

## Important safety notes

- Never commit or share the CAST tokens.
- Stop if the AWS account, Kubernetes context, cluster name, or region is wrong.
- Stop if a checksum or IAM validation fails.
- AI Optimizer storage onboarding and OMNI are not supported by this package.
- See [README.md](README.md) for IAM verification commands, EKS authentication details, troubleshooting, and the complete audited procedure.
