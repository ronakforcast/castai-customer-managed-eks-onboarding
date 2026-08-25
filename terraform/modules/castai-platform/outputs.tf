###############################################################################
# Outputs.
#
# These mirror the four current env-var values the shell script uses so the
# platform-team root module can wire them straight through. The full set of
# IAM names/ARNs is re-exported for downstream consumers (CI, dashboards,
# runbooks).
###############################################################################

output "castai_role_arn" {
  description = "ARN of the customer-managed CAST AI assume role."
  value       = data.aws_iam_role.castai.arn
}

output "castai_role_name" {
  description = "Name of the customer-managed CAST AI assume role."
  value       = data.aws_iam_role.castai.name
}

output "castai_policy_arn" {
  description = "ARN of the customer-managed CAST AI policy."
  value       = data.aws_iam_policy.castai.arn
}

output "castai_inline_policy_name" {
  description = "Name of the inline policy on the CAST AI role (castai-user-policy-<cluster>)."
  value       = local.inline_policy_name
}

output "castai_node_role_arn" {
  description = "ARN of the EC2 node role."
  value       = data.aws_iam_role.node.arn
}

output "castai_node_role_name" {
  description = "Name of the EC2 node role. Must equal cast-<cluster:0:40>-eks-<cluster_id:0:8>."
  value       = data.aws_iam_role.node.name
}

output "castai_instance_profile_arn" {
  description = "ARN of the instance profile containing the node role."
  value       = data.aws_iam_instance_profile.node.arn
}

output "castai_instance_profile_name" {
  description = "Name of the instance profile containing the node role."
  value       = data.aws_iam_instance_profile.node.name
}

output "eks_cluster_authentication_mode" {
  description = "EKS authentication mode reported by data.aws_eks_cluster.existing."
  value       = try(data.aws_eks_cluster.existing.access_config[0].authentication_mode, "CONFIG_MAP")
}

output "eks_access_entry_resolved" {
  description = "Whether the EKS access entry for the node role was resolved."
  value       = local.access_entry
}

output "umbrella_release_name" {
  description = "Name of the umbrella helm_release when install_umbrella = true. Empty otherwise."
  value       = var.install_umbrella ? "castai" : ""
}

output "umbrella_release_namespace" {
  description = "Namespace of the umbrella helm_release."
  value       = var.install_umbrella ? var.castai_namespace : ""
}

output "individual_release_names" {
  description = "Names of helm_release blocks that will be created when install_umbrella = false."
  value = compact([
    var.install_umbrella ? "" : "castai-agent",
    var.install_umbrella ? "" : "castai-cluster-controller",
    var.install_umbrella || !var.install_autoscaler ? "" : "castai-spot-handler",
    var.install_umbrella || (!var.install_autoscaler && !var.install_workload_autoscaler) ? "" : "castai-evictor",
    var.install_umbrella || !var.install_security_agent ? "" : "castai-kvisor",
    var.install_umbrella || !var.install_pod_pinner ? "" : "castai-pod-pinner",
    var.install_umbrella || !var.install_workload_autoscaler ? "" : "castai-workload-autoscaler",
    var.install_umbrella || !var.install_workload_autoscaler ? "" : "castai-workload-autoscaler-exporter",
    var.install_umbrella || !var.install_kentroller ? "" : "castai-kentroller",
    var.install_umbrella || !var.install_pod_mutator ? "" : "pod-mutator",
    var.install_nvidia_device_plugin ? "nvdp" : "",
    var.install_live_migration ? "castai-live" : "",
  ])
}
