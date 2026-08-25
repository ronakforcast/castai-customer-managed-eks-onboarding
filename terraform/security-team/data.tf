data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

# Cluster existence + auth-mode lookup. The auth-mode attribute is what
# the baseline shell script uses to decide whether to create the EKS
# access entry (script lines 56-83). Reading it at plan time lets us
# fail fast if the cluster does not exist or the region is wrong.
data "aws_eks_cluster" "existing" {
  name = var.eks_cluster_name
}

locals {
  # Mirrors the shell script check:
  #   auth_mode=$(aws eks describe-cluster ... --query 'cluster.accessConfig.authenticationMode')
  #   if [[ "$auth_mode" == *API* ]]; then
  is_api_auth_mode = length(regexall("API", try(
    data.aws_eks_cluster.existing.access_config[0].authentication_mode,
    "",
  ))) > 0
}
