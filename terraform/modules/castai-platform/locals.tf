###############################################################################
# Locals: computed values used across data.tf, castai.tf, helm.tf, validation.tf
###############################################################################

locals {
  # Whether the cluster uses EKS API auth mode. The shell script checks this
  # to decide whether to validate the EKS access entry (API mode) versus the
  # aws-auth ConfigMap (CONFIG_MAP mode).
  # access_config is a single-element list in the AWS provider; default to "CONFIG_MAP"
  # only if the cluster attribute is missing (older clusters).
  access_entry = try(
    contains(["API", "API_AND_CONFIG_MAP"], data.aws_eks_cluster.existing.access_config[0].authentication_mode),
    false,
  )

  # CAST requires the node role and instance profile to follow a fixed naming
  # convention. Mirror the shell script's EXPECTED_CASTAI_NODE_ROLE_NAME.
  expected_node_role_name = format(
    "cast-%s-eks-%s",
    substr(var.eks_cluster_name, 0, 40),
    substr(var.castai_cluster_id, 0, 8),
  )

  # The security-team script always names the inline policy
  # castai-user-policy-${EKS_CLUSTER_NAME}. Honour the override if explicitly
  # provided, otherwise compute it.
  inline_policy_name = coalesce(
    var.castai_inline_policy_name,
    "castai-user-policy-${var.eks_cluster_name}",
  )

  ###########################################################################
  # Trust-policy normalisation for validation.
  # The shell script walks every Statement and tolerates Principal.AWS and
  # Action being either a string or a list. We flatten them to a single list
  # so `contains()` checks work uniformly.
  ###########################################################################

  castai_trust_policy     = jsondecode(data.aws_iam_role.castai.assume_role_policy)
  castai_trust_statements = try(local.castai_trust_policy.Statement, [])
  castai_trust_principals = distinct(flatten([
    for stmt in local.castai_trust_statements :
    try(stmt.Principal.AWS, null) != null ? flatten([stmt.Principal.AWS]) : []
  ]))
  castai_trust_external_ids = distinct(flatten([
    for stmt in local.castai_trust_statements :
    try([stmt.Condition.StringEquals["sts:ExternalId"]], [])
  ]))

  node_trust_policy     = jsondecode(data.aws_iam_role.node.assume_role_policy)
  node_trust_statements = try(local.node_trust_policy.Statement, [])
  node_trust_services = distinct(flatten([
    for stmt in local.node_trust_statements :
    try(stmt.Principal.Service, null) != null ? flatten([stmt.Principal.Service]) : []
  ]))
}
