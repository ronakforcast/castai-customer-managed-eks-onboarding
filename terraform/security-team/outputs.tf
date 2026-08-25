###############################################################################
# Contract values handed to the platform team.
#
# These four names/ARNs are what the security team gives the platform team
# to drop into the platform-team module's tfvars. They are exactly the
# variables the current shell-script workflow sets in customer-values.env
# (CASTAI_ROLE_NAME, CASTAI_POLICY_ARN, CASTAI_NODE_ROLE_NAME,
# CASTAI_INSTANCE_PROFILE_NAME).
###############################################################################

output "castai_role_name" {
  description = "Name of the CAST AI assume role. Drop into platform-team var.castai_role_name."
  value       = aws_iam_role.castai.name
}

output "castai_role_arn" {
  description = "ARN of the CAST AI assume role."
  value       = aws_iam_role.castai.arn
}

output "castai_policy_arn" {
  description = "ARN of the customer-managed CastEKSPolicy. Drop into platform-team var.castai_policy_arn."
  value       = aws_iam_policy.castai.arn
}

output "castai_node_role_name" {
  description = "Name of the EC2 node role. Computed locally from the cluster name and CAST cluster ID (cast-<cluster:0:40>-eks-<id:0:8>). Drop into platform-team var.castai_node_role_name."
  value       = aws_iam_role.node.name
}

output "castai_node_role_arn" {
  description = "ARN of the EC2 node role."
  value       = aws_iam_role.node.arn
}

output "castai_instance_profile_name" {
  description = "Name of the IAM instance profile (always equal to castai_node_role_name). Drop into platform-team var.castai_instance_profile_name."
  value       = aws_iam_instance_profile.node.name
}

output "castai_instance_profile_arn" {
  description = "ARN of the IAM instance profile."
  value       = aws_iam_instance_profile.node.arn
}

output "castai_inline_policy_name" {
  description = "Name of the inline policy attached to the CAST AI role (castai-user-policy-<cluster>)."
  value       = aws_iam_role_policy.castai_inline.name
}

output "eks_access_entry_created" {
  description = "Whether the EKS API-mode access entry was created. When false, the cluster uses CONFIG_MAP auth and the node role must be added to aws-auth manually."
  value       = local.eks_access_entry_created
}
