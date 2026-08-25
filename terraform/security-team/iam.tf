###############################################################################
# CAST AI assume role
###############################################################################

# Trust policy for the CAST AI assume role. The baseline shell script
# (security-team-create-iam.sh) builds this JSON via jq with:
#   principal = var.castai_aws_principal_arn
#   external  = var.castai_cluster_id
# and writes it as cast-trust.json.
data "aws_iam_policy_document" "castai_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [var.castai_aws_principal_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.castai_cluster_id]
    }
  }
}

resource "aws_iam_role" "castai" {
  name               = local.effective_castai_role_name
  assume_role_policy = data.aws_iam_policy_document.castai_assume_role.json
}

###############################################################################
# Customer-managed policy: CastEKSPolicy-<cluster>
###############################################################################

resource "aws_iam_policy" "castai" {
  name   = local.effective_castai_policy_name
  policy = local.cast_policy_json
}

# Attachments to the CAST AI role.
resource "aws_iam_role_policy_attachment" "castai_customer" {
  role       = aws_iam_role.castai.name
  policy_arn = aws_iam_policy.castai.arn
}

resource "aws_iam_role_policy_attachment" "castai_ec2_readonly" {
  role       = aws_iam_role.castai.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ReadOnlyAccess"
}

resource "aws_iam_role_policy_attachment" "castai_iam_readonly" {
  role       = aws_iam_role.castai.name
  policy_arn = "arn:aws:iam::aws:policy/IAMReadOnlyAccess"
}

###############################################################################
# Inline policy on the CAST AI role: castai-user-policy-<cluster>
# (security-team-create-iam.sh -> cast-inline-policy.json)
###############################################################################

resource "aws_iam_role_policy" "castai_inline" {
  name   = local.effective_castai_inline_policy_name
  role   = aws_iam_role.castai.id
  policy = local.cast_inline_policy_json
}

###############################################################################
# EC2 node role
###############################################################################

# EC2 trust policy (security-team-create-iam.sh -> node-trust.json)
data "aws_iam_policy_document" "node_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = local.castai_node_role_name
  assume_role_policy = data.aws_iam_policy_document.node_assume_role.json
}

# Worker node managed policies. The shell script attaches the same three
# in a for-loop.
resource "aws_iam_role_policy_attachment" "node_eks_worker_node_policy" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "node_ecr_readonly" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_iam_role_policy_attachment" "node_eks_cni_policy" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

###############################################################################
# Instance profile containing the node role
###############################################################################

resource "aws_iam_instance_profile" "node" {
  name = local.castai_instance_profile_name
  role = aws_iam_role.node.name
}
