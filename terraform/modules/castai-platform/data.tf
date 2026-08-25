###############################################################################
# AWS provider data sources (read-only - no IAM mutation).
# These map 1:1 to the `aws iam ...` and `aws eks ...` calls in the shell
# script's customer-managed IAM validation block.
#
# AWS provider v6 split `aws_iam_role_policies` into two data sources:
#   - aws_iam_role_policies          (inline only, exposes policy_names)
#   - aws_iam_role_attached_policies (managed only, exposes attached_policy_arns)
###############################################################################

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

data "aws_region" "current" {}

data "aws_eks_cluster" "existing" {
  name = var.eks_cluster_name
}

###############################################################################
# Pre-created IAM (security-team owned)
###############################################################################

data "aws_iam_role" "castai" {
  name = var.castai_role_name
}

data "aws_iam_role" "node" {
  name = var.castai_node_role_name
}

data "aws_iam_policy" "castai" {
  arn = var.castai_policy_arn
}

data "aws_iam_instance_profile" "node" {
  name = var.castai_instance_profile_name
}

# Attached managed policies for the CAST role (customer + AWS managed).
data "aws_iam_role_policy_attachments" "castai" {
  role_name = data.aws_iam_role.castai.name
}

# Inline policy names on the CAST role - we assert castai-user-policy-<cluster>
# is present.
data "aws_iam_role_policies" "castai" {
  role_name = data.aws_iam_role.castai.name
}

# Attached managed policies for the EC2 node role.
data "aws_iam_role_policy_attachments" "node" {
  role_name = data.aws_iam_role.node.name
}

###############################################################################
# EKS access entry (only resolved when the cluster is in API auth mode).
# Mirrors the shell script's conditional `aws eks describe-access-entry` block.
###############################################################################

data "aws_eks_access_entry" "node" {
  count = local.access_entry ? 1 : 0

  cluster_name  = var.eks_cluster_name
  principal_arn = data.aws_iam_role.node.arn
}
