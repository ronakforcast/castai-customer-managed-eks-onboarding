variable "aws_region" {
  type        = string
  default     = "eu-central-1"
  description = "AWS region for the EKS cluster."
}

variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster."
}

variable "cluster_version" {
  type        = string
  default     = "1.31"
  description = "Kubernetes version for the EKS cluster."
}

variable "vpc_id" {
  type        = string
  description = "Existing VPC ID for the EKS cluster."
}

variable "vpc_name" {
  type        = string
  description = "Name tag prefix of the existing VPC subnets."
}

variable "node_instance_types" {
  type        = list(string)
  default     = ["t3.medium"]
  description = "EC2 instance types for the managed node group."
}

variable "node_desired_size" {
  type        = number
  default     = 2
  description = "Desired number of nodes."
}

variable "node_min_size" {
  type        = number
  default     = 1
  description = "Minimum number of nodes."
}

variable "node_max_size" {
  type        = number
  default     = 3
  description = "Maximum number of nodes."
}
