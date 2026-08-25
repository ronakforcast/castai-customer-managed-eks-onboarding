output "castai_role_arn" {
  description = "ARN of the customer-managed CAST AI assume role."
  value       = module.castai_platform.castai_role_arn
}

output "castai_role_name" {
  description = "Name of the customer-managed CAST AI assume role."
  value       = module.castai_platform.castai_role_name
}

output "castai_policy_arn" {
  description = "ARN of the customer-managed CAST policy."
  value       = module.castai_platform.castai_policy_arn
}

output "castai_node_role_arn" {
  description = "ARN of the EC2 node role."
  value       = module.castai_platform.castai_node_role_arn
}

output "castai_node_role_name" {
  description = "Name of the EC2 node role."
  value       = module.castai_platform.castai_node_role_name
}

output "castai_instance_profile_arn" {
  description = "ARN of the EC2 instance profile."
  value       = module.castai_platform.castai_instance_profile_arn
}

output "castai_instance_profile_name" {
  description = "Name of the EC2 instance profile."
  value       = module.castai_platform.castai_instance_profile_name
}

output "eks_cluster_authentication_mode" {
  description = "EKS cluster authentication mode."
  value       = module.castai_platform.eks_cluster_authentication_mode
}

output "eks_access_entry_resolved" {
  description = "Whether the EKS access entry for the node role was resolved."
  value       = module.castai_platform.eks_access_entry_resolved
}

output "umbrella_release_name" {
  description = "Name of the umbrella Helm release, if used."
  value       = module.castai_platform.umbrella_release_name
}

output "umbrella_release_namespace" {
  description = "Namespace of the umbrella Helm release, if used."
  value       = module.castai_platform.umbrella_release_namespace
}

output "individual_release_names" {
  description = "Names of the individual Helm releases, if used."
  value       = module.castai_platform.individual_release_names
}
