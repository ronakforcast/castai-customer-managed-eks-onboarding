variable "aws_account_id" {
  type        = string
  description = "Expected AWS account ID."
}

variable "aws_region" {
  type        = string
  description = "AWS region of the EKS cluster."
}

variable "eks_cluster_name" {
  type        = string
  description = "Name of the pre-existing EKS cluster."
}

variable "vpc_id" {
  type        = string
  description = "VPC ID where the EKS cluster runs."
}

variable "private_subnets" {
  type        = list(string)
  description = "Subnet IDs for CAST AI managed node groups."
}

variable "cluster_security_group_id" {
  type        = string
  description = "EKS cluster security group ID."
}

variable "castai_api_token" {
  type        = string
  sensitive   = true
  description = "CAST AI user API token for the castai provider."
}

variable "castai_cluster_token" {
  type        = string
  sensitive   = true
  description = "CAST AI cluster token passed to the Helm agent as global.castai.apiKey."
}

variable "castai_api_url" {
  type        = string
  default     = "https://api.cast.ai"
  description = "CAST AI API URL."
}

variable "castai_grpc_url" {
  type        = string
  default     = "grpc.cast.ai:443"
  description = "CAST AI gRPC URL."
}

variable "castai_kvisor_grpc_url" {
  type        = string
  default     = "kvisor.prod-master.cast.ai:443"
  description = "CAST AI KVISOR gRPC URL."
}

variable "castai_cluster_id" {
  type        = string
  description = "CAST AI cluster UUID from the discovery phase."
}

variable "castai_aws_principal_arn" {
  type        = string
  description = "CAST AI AWS principal ARN from the discovery phase."
}

variable "castai_role_name" {
  type        = string
  description = "Name of the customer-managed CAST AI assume role."
}

variable "castai_policy_arn" {
  type        = string
  description = "ARN of the customer-managed CAST policy."
}

variable "castai_inline_policy_name" {
  type        = string
  default     = ""
  description = "Name of the inline policy on the CAST role. Defaults to castai-user-policy-<cluster>."
}

variable "castai_node_role_name" {
  type        = string
  description = "Name of the EC2 node role."
}

variable "castai_instance_profile_name" {
  type        = string
  description = "Name of the instance profile containing the node role."
}

variable "install_umbrella" {
  type        = bool
  default     = true
  description = "Install single umbrella Helm release."
}

variable "install_autoscaler" {
  type        = bool
  default     = true
  description = "Install autoscaler components."
}

variable "install_workload_autoscaler" {
  type        = bool
  default     = true
  description = "Install workload autoscaler."
}

variable "install_pod_mutator" {
  type        = bool
  default     = true
  description = "Install pod mutator."
}

variable "install_security_agent" {
  type        = bool
  default     = true
  description = "Install security agent (kvisor)."
}

variable "install_pod_pinner" {
  type        = bool
  default     = true
  description = "Install pod pinner."
}

variable "install_kentroller" {
  type        = bool
  default     = false
  description = "Install kentroller."
}

variable "install_nvidia_device_plugin" {
  type        = bool
  default     = false
  description = "Install NVIDIA device plugin."
}

variable "install_live_migration" {
  type        = bool
  default     = false
  description = "Install live migration agent."
}

variable "castai_namespace" {
  type        = string
  default     = "castai-agent"
  description = "Namespace for CAST AI components."
}

variable "castai_helm_repository" {
  type        = string
  default     = "https://castai.github.io/helm-charts"
  description = "CAST AI Helm repository URL."
}

variable "nvidia_helm_repository" {
  type        = string
  default     = "https://nvidia.github.io/k8s-device-plugin"
  description = "NVIDIA device plugin Helm repository URL."
}

variable "helm_release_timeout_seconds" {
  type        = number
  default     = 600
  description = "Helm release timeout in seconds."
}

variable "kubeconfig_path" {
  type        = string
  default     = "~/.kube/config"
  description = "Path to the kubeconfig file for the Helm provider."
}
