variable "aws_account_id" {
  description = "AWS account ID where the IAM resources will be created. Used both for ARN construction and provider-level validation."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

variable "aws_region" {
  description = "AWS region of the existing EKS cluster (e.g. eu-west-1)."
  type        = string
}

variable "eks_cluster_name" {
  description = "Exact name of the existing EKS cluster (1-100 characters)."
  type        = string

  validation {
    condition     = length(var.eks_cluster_name) > 0 && length(var.eks_cluster_name) <= 100
    error_message = "eks_cluster_name must be between 1 and 100 characters."
  }
}

variable "eks_vpc_id" {
  description = "VPC ID of the EKS cluster (e.g. vpc-0abc123...). Used by the inline policy's subnet RunInstances restriction."
  type        = string

  validation {
    condition     = can(regex("^vpc-[0-9a-f]{8,17}$", var.eks_vpc_id))
    error_message = "eks_vpc_id must look like vpc- followed by 8-17 hex characters."
  }
}

variable "castai_cluster_id" {
  description = "CAST AI cluster UUID. Used as sts:ExternalId in the trust policy and as the suffix of the node role / instance profile names."
  type        = string

  validation {
    condition     = length(var.castai_cluster_id) > 0
    error_message = "castai_cluster_id must not be empty."
  }
}

variable "castai_aws_principal_arn" {
  description = "ARN of the CAST AI AWS principal (e.g. arn:aws:iam::314064072940:user/castai-eks-...) that will assume the CAST AI role."
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-zA-Z-]*:iam::[0-9]{12}:.+$", var.castai_aws_principal_arn))
    error_message = "castai_aws_principal_arn must be a valid IAM ARN."
  }
}

variable "castai_role_name" {
  description = "Optional override for the CAST AI assume role name. Defaults to castai-eks-<eks_cluster_name>."
  type        = string
  default     = null
}

variable "castai_policy_name" {
  description = "Optional override for the customer-managed IAM policy name. Defaults to CastEKSPolicy-<eks_cluster_name>."
  type        = string
  default     = null
}

variable "castai_inline_policy_name" {
  description = "Optional override for the inline policy name on the CAST AI role. Defaults to castai-user-policy-<eks_cluster_name>."
  type        = string
  default     = null
}
