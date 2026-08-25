###############################################################################
# Helm releases for CAST AI components.
#
# Two modes:
#   - Umbrella (default): single helm_release.castai covering every component.
#   - Individual: per-component helm_release blocks matching the shell
#     script's standalone install flow.
#
# Release names match the script exactly so kubectl-driven validation
# (`helm status castai --namespace castai-agent`) keeps working.
###############################################################################

###############################################################################
# Umbrella mode: single release named "castai".
###############################################################################

resource "helm_release" "castai" {
  count = var.install_umbrella ? 1 : 0

  name             = "castai"
  repository       = var.castai_helm_repository
  chart            = "castai"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  # The shell script uses --reset-then-reuse-values on subsequent runs. For the
  # initial install this is equivalent to --install.
  reset_values = false
  reuse_values = false

  set = [
    {
      name  = "tags.readonly"
      value = "false"
    },
    {
      name  = "tags.full"
      value = "true"
    },
    {
      name  = "global.castai.provider"
      value = "eks"
    },
    # Phase 1 leaves spot-handler disabled. Re-enable here because the
    # condition field in the umbrella chart takes precedence over tags.
    {
      name  = "autoscaler.castai-spot-handler.enabled"
      value = "true"
    },
    {
      name  = "autoscaler.castai-cluster-controller.autoscaling.enabled"
      value = tostring(var.install_autoscaler)
    },
    {
      name  = "autoscaler.castai-evictor.replicaCount"
      value = var.install_workload_autoscaler ? "1" : "0"
    },
    {
      name  = "autoscaler.castai-kvisor.enabled"
      value = tostring(var.install_security_agent)
    },
    {
      name  = "autoscaler.castai-kvisor.castai.grpcAddr"
      value = var.castai_kvisor_grpc_url
    },
    {
      name  = "autoscaler.castai-kvisor.controller.enabled"
      value = "true"
    },
    {
      name  = "autoscaler.castai-kvisor.controller.extraArgs.cloud-provider"
      value = "eks"
    },
    {
      name  = "autoscaler.castai-kvisor.agent.enabled"
      value = "true"
    },
    {
      name  = "autoscaler.castai-kvisor.agent.extraArgs.stats-enabled"
      value = "true"
    },
    {
      name  = "autoscaler.castai-kvisor.agent.extraArgs.storage-stats-enabled"
      value = "true"
    },
    {
      name  = "autoscaler.castai-live.castai-aws-vpc-cni.enabled"
      value = "true"
    },
    {
      name  = "autoscaler.castai-workload-autoscaler.enabled"
      value = tostring(var.install_workload_autoscaler)
    },
    {
      name  = "autoscaler.castai-workload-autoscaler-exporter.enabled"
      value = tostring(var.install_workload_autoscaler)
    },
    {
      name  = "autoscaler.castai-pod-mutator.enabled"
      value = tostring(var.install_pod_mutator)
    },
  ]

  # Sensitive values must use set_sensitive.
  set_sensitive = [
    {
      name  = "global.castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

###############################################################################
# Individual mode: per-component releases.
###############################################################################

# castai-agent - always installed in individual mode (mirrors `enable_base_components`).
resource "helm_release" "castai_agent" {
  count = var.install_umbrella ? 0 : 1

  name             = "castai-agent"
  repository       = var.castai_helm_repository
  chart            = "castai-agent"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  set = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.apiURL"
      value = var.castai_api_url
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-cluster-controller - always installed in individual mode.
resource "helm_release" "castai_cluster_controller" {
  count = var.install_umbrella ? 0 : 1

  name             = "castai-cluster-controller"
  repository       = var.castai_helm_repository
  chart            = "castai-cluster-controller"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  set = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.apiURL"
      value = var.castai_api_url
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
    {
      name  = "autoscaling.enabled"
      value = tostring(var.install_autoscaler)
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-spot-handler - gated by install_autoscaler (mirrors phase2Permissions flag).
resource "helm_release" "castai_spot_handler" {
  count = var.install_umbrella ? 0 : (var.install_autoscaler ? 1 : 0)

  name             = "castai-spot-handler"
  repository       = var.castai_helm_repository
  chart            = "castai-spot-handler"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  set = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.apiURL"
      value = var.castai_api_url
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
    {
      name  = "castai.provider"
      value = "aws"
    },
    {
      name  = "castai.clusterIdConfigMapKeyRef.name"
      value = "null"
    },
    {
      name  = "castai.clusterIdSecretKeyRef.name"
      value = "null"
    },
    {
      name  = "phase2Permissions"
      value = tostring(var.install_autoscaler)
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-evictor - gated by install_autoscaler (in umbrella mode the
# replicaCount flag controls this instead).
resource "helm_release" "castai_evictor" {
  count = var.install_umbrella ? 0 : (var.install_autoscaler || var.install_workload_autoscaler ? 1 : 0)

  name             = "castai-evictor"
  repository       = var.castai_helm_repository
  chart            = "castai-evictor"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  # Shell script sets replicaCount=-0 by default for autoscaler-only mode.
  set = [
    {
      name  = "replicaCount"
      value = var.install_workload_autoscaler ? "1" : "0"
    },
    {
      name  = "image.repository"
      value = "us-docker.pkg.dev/castai-hub/library/evictor"
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-kvisor - gated by install_security_agent.
resource "helm_release" "castai_kvisor" {
  count = var.install_umbrella ? 0 : (var.install_security_agent ? 1 : 0)

  name             = "castai-kvisor"
  repository       = var.castai_helm_repository
  chart            = "castai-kvisor"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  reset_values = false
  reuse_values = true

  set = [
    {
      name  = "castai.apiURL"
      value = var.castai_api_url
    },
    {
      name  = "castai.grpcAddr"
      value = var.castai_kvisor_grpc_url
    },
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
    {
      name  = "castai.clusterIdConfigMapKeyRef.name"
      value = "null"
    },
    {
      name  = "castai.clusterIdSecretKeyRef.name"
      value = "null"
    },
    {
      name  = "controller.enabled"
      value = "true"
    },
    {
      name  = "controller.extraArgs.cloud-provider"
      value = "eks"
    },
    {
      name  = "agent.enabled"
      value = "true"
    },
    {
      name  = "agent.extraArgs.stats-enabled"
      value = "true"
    },
    {
      name  = "agent.extraArgs.storage-stats-enabled"
      value = "true"
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-pod-pinner - gated by install_pod_pinner.
resource "helm_release" "castai_pod_pinner" {
  count = var.install_umbrella ? 0 : (var.install_pod_pinner ? 1 : 0)

  name             = "castai-pod-pinner"
  repository       = var.castai_helm_repository
  chart            = "castai-pod-pinner"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  set = [
    {
      name  = "castai.apiURL"
      value = var.castai_api_url
    },
    {
      name  = "castai.grpcURL"
      value = var.castai_grpc_url
    },
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
    {
      name  = "replicaCount"
      value = "0"
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-workload-autoscaler - gated by install_workload_autoscaler.
resource "helm_release" "castai_workload_autoscaler" {
  count = var.install_umbrella ? 0 : (var.install_workload_autoscaler ? 1 : 0)

  name             = "castai-workload-autoscaler"
  repository       = var.castai_helm_repository
  chart            = "castai-workload-autoscaler"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  reset_values = false
  reuse_values = true

  set = [
    {
      name  = "castai.apiKeySecretRef"
      value = "castai-cluster-controller"
    },
    {
      name  = "castai.configMapRef"
      value = "castai-cluster-controller"
    },
    {
      name  = "castai.telemetryURL"
      value = "telemetry.prod-master.cast.ai:443"
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-workload-autoscaler-exporter - gated by install_workload_autoscaler.
resource "helm_release" "castai_workload_autoscaler_exporter" {
  count = var.install_umbrella ? 0 : (var.install_workload_autoscaler ? 1 : 0)

  name             = "castai-workload-autoscaler-exporter"
  repository       = var.castai_helm_repository
  chart            = "castai-workload-autoscaler-exporter"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  reset_values = false
  reuse_values = true

  set = [
    {
      name  = "castai.apiKeySecretRef"
      value = "castai-cluster-controller"
    },
    {
      name  = "castai.configMapRef"
      value = "castai-cluster-controller"
    },
    {
      name  = "castai.telemetryURL"
      value = "telemetry.prod-master.cast.ai:443"
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-kentroller - opt-in (matches INSTALL_KENT in the shell script).
resource "helm_release" "castai_kentroller" {
  count = var.install_umbrella ? 0 : (var.install_kentroller ? 1 : 0)

  name             = "castai-kentroller"
  repository       = var.castai_helm_repository
  chart            = "castai-kentroller"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  set = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
    {
      name  = "castai.apiURL"
      value = var.castai_api_url
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# castai-pod-mutator - gated by install_pod_mutator.
resource "helm_release" "castai_pod_mutator" {
  count = var.install_umbrella ? 0 : (var.install_pod_mutator ? 1 : 0)

  name             = "pod-mutator"
  repository       = var.castai_helm_repository
  chart            = "castai-pod-mutator"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  set = [
    {
      name  = "castai.apiUrl"
      value = var.castai_api_url
    },
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}

# nvidia-device-plugin - gated by install_nvidia_device_plugin.
resource "helm_release" "nvidia_device_plugin" {
  count = var.install_nvidia_device_plugin ? 1 : 0

  name             = "nvdp"
  repository       = var.nvidia_helm_repository
  chart            = "nvidia-device-plugin"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  values = [
    <<-YAML
    nodeSelector:
      nvidia.com/gpu: "true"
    tolerations:
      - key: CriticalAddonsOnly
        operator: Exists
      - effect: NoSchedule
        key: nvidia.com/gpu
        operator: Exists
      - key: scheduling.cast.ai/spot
        operator: Exists
      - key: scheduling.cast.ai/scoped-autoscaler
        operator: Exists
      - key: scheduling.cast.ai/node-template
        operator: Exists
    affinity:
      nodeAffinity:
        requiredDuringSchedulingIgnoredDuringExecution:
          nodeSelectorTerms:
            - matchExpressions:
                - key: feature.node.kubernetes.io/pci-10de.present
                  operator: In
                  values: ["true"]
                - key: nvidia.com/gpu.dra
                  operator: NotIn
                  values: ["true"]
            - matchExpressions:
                - key: feature.node.kubernetes.io/cpu-model.vendor_id
                  operator: In
                  values: ["NVIDIA"]
                - key: nvidia.com/gpu.dra
                  operator: NotIn
                  values: ["true"]
            - matchExpressions:
                - key: nvidia.com/gpu.present
                  operator: In
                  values: ["true"]
                - key: nvidia.com/gpu.dra
                  operator: NotIn
                  values: ["true"]
    YAML
  ]
}

# castai-live - gated by install_live_migration.
resource "helm_release" "castai_live" {
  count = var.install_live_migration ? 1 : 0

  name             = "castai-live"
  repository       = var.castai_helm_repository
  chart            = "castai-live"
  namespace        = var.castai_namespace
  create_namespace = true
  atomic           = false
  wait             = false
  timeout          = var.helm_release_timeout_seconds

  set = [
    {
      name  = "castai.apiUrl"
      value = var.castai_api_url
    },
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
    {
      name  = "castai.clusterID"
      value = var.castai_cluster_id
    },
    {
      name  = "castai-aws-vpc-cni.enabled"
      value = "true"
    },
  ]

  set_sensitive = [
    {
      name  = "castai.apiKey"
      value = var.castai_cluster_token
    },
  ]

  depends_on = [module.castai-eks-cluster]
}
