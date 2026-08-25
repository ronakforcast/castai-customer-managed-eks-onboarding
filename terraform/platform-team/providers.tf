provider "aws" {
  region = var.aws_region

  # Defense-in-depth: fail if the active AWS account is not the intended one.
  allowed_account_ids = [var.aws_account_id]
}

provider "castai" {
  api_token = var.castai_api_token
  api_url   = var.castai_api_url
}

provider "helm" {
  kubernetes = {
    config_path = var.kubeconfig_path
  }
}
