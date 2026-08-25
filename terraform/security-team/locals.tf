locals {
  # ---------------------------------------------------------------------------
  # Naming
  # ---------------------------------------------------------------------------
  # The node role and instance profile names are NOT overridable. CAST AI
  # resolves the instance profile by exact name and the baseline shell
  # script enforces this with an explicit error. We mirror that constraint
  # by computing them locally and never exposing them as variables.
  node_name_suffix             = substr(var.eks_cluster_name, 0, 40)
  cluster_id_suffix            = substr(var.castai_cluster_id, 0, 8)
  castai_node_role_name        = "cast-${local.node_name_suffix}-eks-${local.cluster_id_suffix}"
  castai_instance_profile_name = local.castai_node_role_name # always equal

  # Effective resource names (with optional overrides). The two values
  # above are the only names that are *forced*; the rest can still be
  # customized for backwards compatibility with the shell script's env vars.
  effective_castai_role_name = coalesce(
    var.castai_role_name,
    "castai-eks-${var.eks_cluster_name}",
  )
  effective_castai_policy_name = coalesce(
    var.castai_policy_name,
    "CastEKSPolicy-${var.eks_cluster_name}",
  )
  effective_castai_inline_policy_name = coalesce(
    var.castai_inline_policy_name,
    "castai-user-policy-${var.eks_cluster_name}",
  )

  # ---------------------------------------------------------------------------
  # ARNs
  # ---------------------------------------------------------------------------
  castai_policy_arn    = "arn:aws:iam::${var.aws_account_id}:policy/${local.effective_castai_policy_name}"
  castai_role_arn      = "arn:aws:iam::${var.aws_account_id}:role/${local.effective_castai_role_name}"
  castai_node_role_arn = "arn:aws:iam::${var.aws_account_id}:role/${local.castai_node_role_name}"

  # ---------------------------------------------------------------------------
  # Tag keys (duplicated literally from the shell script so the policy JSON
  # below is byte-for-byte equivalent to security-team-create-iam.sh)
  # ---------------------------------------------------------------------------
  cluster_tag_key = "kubernetes.io/cluster/${var.eks_cluster_name}"

  # ---------------------------------------------------------------------------
  # Customer-managed policy body (security-team-create-iam.sh -> cast-policy.json)
  # ---------------------------------------------------------------------------
  cast_policy_json = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "PassRoleEC2"
        Effect    = "Allow"
        Action    = "iam:PassRole"
        Resource  = "arn:aws:iam::*:role/*"
        Condition = { StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" } }
      },
      {
        Sid       = "PassRoleEKS"
        Effect    = "Allow"
        Action    = "iam:PassRole"
        Resource  = "arn:aws:iam::*:role/*"
        Condition = { StringEquals = { "iam:PassedToService" = "eks.amazonaws.com" } }
      },
      {
        Sid    = "NonResourcePermissions"
        Effect = "Allow"
        Action = [
          "iam:CreateServiceLinkedRole",
          "ec2:CreateTags",
          "ec2:DeleteKeyPair",
          "ec2:DescribeCapacityReservations",
          "ec2:ImportKeyPair",
        ]
        Resource = "*"
      },
      {
        Sid    = "RunInstancesPermissions"
        Effect = "Allow"
        Action = "ec2:RunInstances"
        Resource = [
          "arn:aws:ec2:*:${var.aws_account_id}:capacity-reservation/*",
          "arn:aws:ec2:*:${var.aws_account_id}:instance/*",
          "arn:aws:ec2:*:${var.aws_account_id}:key-pair/*",
          "arn:aws:ec2:*:${var.aws_account_id}:network-interface/*",
          "arn:aws:ec2:*:${var.aws_account_id}:security-group/*",
          "arn:aws:ec2:*:${var.aws_account_id}:volume/*",
          "arn:aws:ec2:*::image/*",
        ]
      },
    ]
  })

  # ---------------------------------------------------------------------------
  # Inline policy body (security-team-create-iam.sh -> cast-inline-policy.json)
  # ---------------------------------------------------------------------------
  cast_inline_policy_json = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "RunInstancesTagRestriction"
        Effect    = "Allow"
        Action    = "ec2:RunInstances"
        Resource  = "arn:aws:ec2:${var.aws_region}:${var.aws_account_id}:instance/*"
        Condition = { StringEquals = { (local.cluster_tag_key) = "owned" } }
      },
      {
        Sid       = "RunInstancesVpcRestriction"
        Effect    = "Allow"
        Action    = "ec2:RunInstances"
        Resource  = "arn:aws:ec2:${var.aws_region}:${var.aws_account_id}:subnet/*"
        Condition = { StringEquals = { "ec2:Vpc" = "arn:aws:ec2:${var.aws_region}:${var.aws_account_id}:vpc/${var.eks_vpc_id}" } }
      },
      {
        Sid    = "InstanceActionsTagRestriction"
        Effect = "Allow"
        Action = [
          "ec2:TerminateInstances",
          "ec2:StartInstances",
          "ec2:StopInstances",
          "ec2:CreateTags",
        ]
        Resource = "arn:aws:ec2:${var.aws_region}:${var.aws_account_id}:instance/*"
        Condition = {
          StringEquals = {
            "ec2:ResourceTag/${local.cluster_tag_key}" = ["owned", "shared"]
          }
        }
      },
      {
        Sid    = "AutoscalingActionsTagRestriction"
        Effect = "Allow"
        Action = [
          "autoscaling:UpdateAutoScalingGroup",
          "autoscaling:CreateAutoScalingGroup",
          "autoscaling:DeleteAutoScalingGroup",
          "autoscaling:SuspendProcesses",
          "autoscaling:ResumeProcesses",
          "autoscaling:TerminateInstanceInAutoScalingGroup",
        ]
        Resource = "arn:aws:autoscaling:${var.aws_region}:${var.aws_account_id}:autoScalingGroup:*:autoScalingGroupName/*"
        Condition = {
          StringEquals = {
            "autoscaling:ResourceTag/${local.cluster_tag_key}" = ["owned", "shared"]
          }
        }
      },
      {
        Sid    = "EKS"
        Effect = "Allow"
        Action = [
          "eks:Describe*",
          "eks:List*",
          "eks:TagResource",
          "eks:UntagResource",
          "eks:CreateNodegroup",
          "eks:DeleteNodegroup",
        ]
        Resource = [
          "arn:aws:eks:${var.aws_region}:${var.aws_account_id}:cluster/${var.eks_cluster_name}",
          "arn:aws:eks:${var.aws_region}:${var.aws_account_id}:nodegroup/${var.eks_cluster_name}/*/*",
        ]
      },
      {
        Sid       = "CreateLaunchTemplateWithTag"
        Effect    = "Allow"
        Action    = "ec2:CreateLaunchTemplate"
        Resource  = "*"
        Condition = { StringEquals = { "aws:RequestTag/${local.cluster_tag_key}" = "owned" } }
      },
      {
        Sid    = "ManageLaunchTemplatesAndCreateNodeGroupWithLaunchTemplate"
        Effect = "Allow"
        Action = [
          "ec2:DescribeLaunchTemplates",
          "ec2:DeleteLaunchTemplate",
          "ec2:CreateLaunchTemplateVersion",
          "ec2:DescribeLaunchTemplateVersions",
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/${local.cluster_tag_key}" = "owned"
          }
        }
      },
      {
        Sid       = "RunInstancesForEKSNodegroups"
        Effect    = "Allow"
        Action    = "ec2:RunInstances"
        Resource  = "arn:aws:ec2:*:*:launch-template/*"
        Condition = { StringEquals = { "aws:ResourceTag/${local.cluster_tag_key}" = "owned" } }
      },
    ]
  })
}
