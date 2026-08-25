###############################################################################
# AWS / EKS inputs
###############################################################################

variable "aws_account_id" {
  type        = string
  description = "Expected AWS account ID. Validated against data.aws_caller_identity.current.account_id at plan time."
}

variable "aws_region" {
  type        = string
  description = "AWS region of the EKS cluster. Used as the EKS API region and to scope policy ARNs."
}

variable "eks_cluster_name" {
  type        = string
  description = "Name of the pre-existing EKS cluster."
}

variable "vpc_id" {
  type        = string
  description = "VPC ID where the EKS cluster runs. Forwarded to the castai/eks-cluster module."
}

variable "private_subnets" {
  type        = list(string)
  description = "Subnet IDs for CAST AI managed node groups."
}

variable "cluster_security_group_id" {
  type        = string
  description = "EKS cluster security group ID. Attached to CAST node groups."
}

###############################################################################
# CAST AI inputs
###############################################################################

variable "castai_api_token" {
  type        = string
  sensitive   = true
  description = "CAST AI user API token. Used by the castai provider to register the cluster. Same value the shell script reads from customer-values.env (CASTAI_API_TOKEN)."
}

variable "castai_cluster_token" {
  type        = string
  sensitive   = true
  description = "CAST AI cluster token used by the Helm agent components as global.castai.apiKey."
}

variable "castai_api_url" {
  type        = string
  default     = "https://api.cast.ai"
  description = "CAST AI API URL. Mirrors CASTAI_API_URL from the shell script."
}

variable "castai_grpc_url" {
  type        = string
  default     = "grpc.cast.ai:443"
  description = "CAST AI gRPC URL. Used by components that speak the CAST AI control plane gRPC."
}

variable "castai_kvisor_grpc_url" {
  type        = string
  default     = "kvisor.prod-master.cast.ai:443"
  description = "CAST AI kvisor gRPC URL. Mirrors CASTAI_KVISOR_GRPC_URL."
}

variable "castai_cluster_id" {
  type        = string
  description = "CAST AI cluster UUID. Sourced from the discovery phase (CASTAI_CLUSTER_ID). Used to validate the sts:ExternalId trust condition."
}

variable "castai_aws_principal_arn" {
  type        = string
  description = "CAST AI AWS principal ARN that is allowed to assume the customer-managed CAST role. Sourced from the discovery phase (CASTAI_AWS_PRINCIPAL_ARN). Used to validate the trust policy Principal."
}

###############################################################################
# Pre-created IAM contract (security-team outputs)
###############################################################################

variable "castai_role_name" {
  type        = string
  description = "Name of the customer-managed CAST AI assume role. Created by the security team."
}

variable "castai_policy_arn" {
  type        = string
  description = "ARN of the customer-managed policy (CastEKSPolicy-<cluster>) attached to the CAST role."
}

variable "castai_inline_policy_name" {
  type        = string
  default     = ""
  description = "Name of the inline policy on the CAST role. Defaults to castai-user-policy-<cluster> when empty, matching the security-team script."
}

variable "castai_node_role_name" {
  type        = string
  description = "Name of the EC2 node role. Created by the security team. Must equal cast-<cluster:0:40>-eks-<cluster_id:0:8>."
}

variable "castai_instance_profile_name" {
  type        = string
  description = "Name of the instance profile containing the node role. Must equal castai_node_role_name."
}

variable "required_cast_role_policies" {
  type = list(string)
  default = [
    "arn:aws:iam::aws:policy/AmazonEC2ReadOnlyAccess",
    "arn:aws:iam::aws:policy/IAMReadOnlyAccess",
  ]
  description = "AWS managed policy ARNs that must be attached to the CAST role, in addition to var.castai_policy_arn."
}

variable "required_node_role_policies" {
  type = list(string)
  default = [
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
  ]
  description = "AWS managed policy ARNs that must be attached to the node role."
}

###############################################################################
# Feature flags (mirrors INSTALL_* env vars from the shell script)
###############################################################################

variable "install_umbrella" {
  type        = bool
  default     = true
  description = "If true, install a single helm_release.castai umbrella chart. If false, install each CAST component as a separate Helm release."
}

variable "install_autoscaler" {
  type        = bool
  default     = true
  description = "Install spot-handler + evictor (autoscaler). Only used when install_umbrella = false; in umbrella mode it toggles autoscaler.castai-spot-handler.enabled and the cluster-controller autoscaling flag."
}

variable "install_workload_autoscaler" {
  type        = bool
  default     = true
  description = "Install castai-workload-autoscaler and castai-workload-autoscaler-exporter. Also gates castai-evictor.replicaCount in umbrella mode."
}

variable "install_pod_mutator" {
  type        = bool
  default     = true
  description = "Install castai-pod-mutator. Only used when install_umbrella = false."
}

variable "install_security_agent" {
  type        = bool
  default     = true
  description = "Install castai-kvisor (controller + agent). Only used when install_umbrella = false."
}

variable "install_pod_pinner" {
  type        = bool
  default     = true
  description = "Install castai-pod-pinner. Only used when install_umbrella = false."
}

variable "install_kentroller" {
  type        = bool
  default     = false
  description = "Install castai-kentroller. Opt-in, matching the shell script's INSTALL_KENT flag (not in the default install set)."
}

variable "install_nvidia_device_plugin" {
  type        = bool
  default     = false
  description = "Install nvidia-device-plugin from the nvdp Helm repository. Required for GPU support."
}

variable "install_live_migration" {
  type        = bool
  default     = false
  description = "Install castai-live (live migration agent)."
}

###############################################################################
# Fail-closed flags (the shell script rejects these - we do too)
###############################################################################

variable "install_ai_optimizer_proxy" {
  type        = bool
  default     = false
  description = "AI Optimizer Proxy. Not supported by this customer-managed IAM workflow because it requires additional IAM mutations."
  validation {
    condition     = !var.install_ai_optimizer_proxy
    error_message = "install_ai_optimizer_proxy requires additional IAM mutations and is not supported by this customer-managed IAM workflow."
  }
}

variable "install_ai_optimizer_storage" {
  type        = bool
  default     = false
  description = "AI Optimizer Storage. Not supported by this customer-managed IAM workflow because it creates an IAM user and S3 bucket policy."
  validation {
    condition     = !var.install_ai_optimizer_storage
    error_message = "install_ai_optimizer_storage requires additional IAM mutations and is not supported by this customer-managed IAM workflow."
  }
}

variable "install_omni" {
  type        = bool
  default     = false
  description = "OMNI. Not supported because it executes an additional remote onboarding script."
  validation {
    condition     = !var.install_omni
    error_message = "install_omni executes an additional remote onboarding script and is not supported by this pinned workflow."
  }
}

###############################################################################
# Helm configuration
###############################################################################

variable "castai_namespace" {
  type        = string
  default     = "castai-agent"
  description = "Kubernetes namespace where CAST AI components are installed. Assumed to already exist (created in phase 1)."
}

variable "castai_helm_repository" {
  type        = string
  default     = "https://castai.github.io/helm-charts"
  description = "Helm repository URL for CAST AI charts."
}

variable "nvidia_helm_repository" {
  type        = string
  default     = "https://nvidia.github.io/k8s-device-plugin"
  description = "Helm repository URL for the NVIDIA device plugin."
}

variable "helm_release_timeout_seconds" {
  type        = number
  default     = 600
  description = "Helm timeout in seconds applied to each helm_release."
}
