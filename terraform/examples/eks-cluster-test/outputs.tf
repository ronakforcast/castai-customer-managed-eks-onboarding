output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS cluster endpoint."
  value       = module.eks.cluster_endpoint
}

output "cluster_version" {
  description = "EKS cluster version."
  value       = module.eks.cluster_version
}

output "vpc_id" {
  description = "VPC ID."
  value       = data.aws_vpc.existing.id
}

output "private_subnets" {
  description = "Private subnet IDs."
  value       = data.aws_subnets.private.ids
}

output "public_subnets" {
  description = "Public subnet IDs."
  value       = data.aws_subnets.public.ids
}

output "cluster_security_group_id" {
  description = "EKS cluster security group ID."
  value       = module.eks.cluster_security_group_id
}

output "node_security_group_id" {
  description = "EKS node shared security group ID."
  value       = module.eks.node_security_group_id
}

output "cluster_iam_role_arn" {
  description = "IAM role ARN of the EKS control plane."
  value       = module.eks.cluster_iam_role_arn
}
