###############################################################################
# CAST AI cluster registration + node configuration.
#
# This module uses the castai/eks-cluster/castai Terraform module which
# internally creates:
#   - castai_eks_clusterid (resolves the CAST cluster UUID)
#   - castai_eks_cluster   (registers the cluster + the assume role)
#   - castai_eks_user_arn  (discovers the CAST AWS principal)
#   - castai_node_configuration(s)
#   - the CAST node security group referenced in node_configurations
#
# Per the spec we MUST NOT also create a standalone `castai_eks_cluster`
# resource - the module handles cluster registration and assume-role
# registration together. Setting `aws_assume_role_arn = data.aws_iam_role.castai.arn`
# is what triggers the CAST-side `POST /v1/.../eks/assume-role` call that the
# shell script performs at line ~870.
###############################################################################

module "castai-eks-cluster" {
  source  = "castai/eks-cluster/castai"
  version = "~> 14.1"

  api_url                = var.castai_api_url
  castai_api_token       = var.castai_api_token
  grpc_url               = var.castai_grpc_url
  wait_for_cluster_ready = false

  aws_account_id      = data.aws_caller_identity.current.account_id
  aws_cluster_region  = var.aws_region
  aws_cluster_name    = var.eks_cluster_name
  aws_assume_role_arn = data.aws_iam_role.castai.arn

  default_node_configuration_name = "default"

  node_configurations = {
    default = {
      subnets              = var.private_subnets
      security_groups      = [var.cluster_security_group_id]
      instance_profile_arn = data.aws_iam_instance_profile.node.arn
    }
  }

  # Validation runs via `check` blocks in validation.tf. Check blocks are
  # evaluated during plan and apply, so failed IAM validation will block
  # cluster registration automatically. We don't need an explicit depends_on
  # because the data sources the module consumes (data.aws_iam_role.castai,
  # data.aws_iam_instance_profile.node) are shared with the check blocks.
}
