module "castai_platform" {
  source = "../modules/castai-platform"

  aws_account_id   = var.aws_account_id
  aws_region       = var.aws_region
  eks_cluster_name = var.eks_cluster_name

  vpc_id                    = var.vpc_id
  private_subnets           = var.private_subnets
  cluster_security_group_id = var.cluster_security_group_id

  castai_api_token         = var.castai_api_token
  castai_cluster_token     = var.castai_cluster_token
  castai_api_url           = var.castai_api_url
  castai_grpc_url          = var.castai_grpc_url
  castai_kvisor_grpc_url   = var.castai_kvisor_grpc_url
  castai_cluster_id        = var.castai_cluster_id
  castai_aws_principal_arn = var.castai_aws_principal_arn

  castai_role_name             = var.castai_role_name
  castai_policy_arn            = var.castai_policy_arn
  castai_inline_policy_name    = var.castai_inline_policy_name
  castai_node_role_name        = var.castai_node_role_name
  castai_instance_profile_name = var.castai_instance_profile_name

  install_umbrella             = var.install_umbrella
  install_autoscaler           = var.install_autoscaler
  install_workload_autoscaler  = var.install_workload_autoscaler
  install_pod_mutator          = var.install_pod_mutator
  install_security_agent       = var.install_security_agent
  install_pod_pinner           = var.install_pod_pinner
  install_kentroller           = var.install_kentroller
  install_nvidia_device_plugin = var.install_nvidia_device_plugin
  install_live_migration       = var.install_live_migration

  castai_namespace             = var.castai_namespace
  castai_helm_repository       = var.castai_helm_repository
  nvidia_helm_repository       = var.nvidia_helm_repository
  helm_release_timeout_seconds = var.helm_release_timeout_seconds
}
