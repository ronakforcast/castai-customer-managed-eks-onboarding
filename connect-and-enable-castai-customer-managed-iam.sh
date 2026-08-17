#!/bin/bash
# CUSTOMER-MANAGED IAM STAGE-1 PATCH
# Upstream SHA-256: 1b8c72fce77a8e1d111ac5e97e0d4ca28cec6c896225d66d7e8a8c75ea303306
# Routes the generated credentials wrapper to a pinned local EKS script.
set -euo pipefail

# Log collection
#!/bin/bash
# Log collection for onboarding scripts

_CASTAI_LOG_FILE=""
_CASTAI_LOG_NAME=""
_CASTAI_LOG_PROVIDER=""
_CASTAI_LOG_VERSION=""

setup_log_collector() {
  local name="$1" provider="$2" version="${3:-unknown}"

  # Resolve: explicit override > feature flag default > off
  local send_logs="${SEND_ONBOARDING_LOGS:-${SEND_ONBOARDING_LOGS_FEATURE_FLAG:-}}"
  if [[ "$send_logs" != "true" ]]; then
    return 0
  fi
  # Prevent child scripts from double-collecting
  export SEND_ONBOARDING_LOGS=false

  # Skip if required env vars missing
  if [[ -z "${CASTAI_API_TOKEN:-}" || -z "${CASTAI_API_URL:-}" ]]; then
    return 0
  fi

  # Best-effort: wrap setup in error handling
  _CASTAI_LOG_FILE=$(mktemp 2>/dev/null) || return 0

  _CASTAI_LOG_NAME="$name"
  _CASTAI_LOG_PROVIDER="$provider"
  _CASTAI_LOG_VERSION="$version"

  # Redirect stdout and stderr independently to both terminal and log file
  # stdout -> tee -> file + stdout
  # stderr -> tee -> file + stderr (not merged with stdout)
  exec > >(tee -a "$_CASTAI_LOG_FILE") 2> >(tee -a "$_CASTAI_LOG_FILE" >&2) || {
    rm -f "$_CASTAI_LOG_FILE" 2>/dev/null
    _CASTAI_LOG_FILE=""
    return 0
  }

  trap '_send_logs $?' EXIT || return 0
}

_send_logs() {
  if [[ -z "${CASTAI_CLUSTER_ID:-}" ]]; then
    return 0
  fi
  local exit_code="${1:-0}"
  local logs_content=""
  local component=""
  local log_level=2
  local metadata="{}"
  local chunk_num=0
  local chunk=""
  local line=""
  local max_chunk_size=8192

  # Early exit if no log file
  [[ -z "${_CASTAI_LOG_FILE:-}" || ! -f "${_CASTAI_LOG_FILE:-}" ]] && return 0

  # Read and cleanup log file
  logs_content=$(cat "$_CASTAI_LOG_FILE" 2>/dev/null) || logs_content=""
  rm -f "$_CASTAI_LOG_FILE" 2>/dev/null || true

  # Exit if no content
  [[ -z "$logs_content" ]] && return 0

  component="onboarding-${_CASTAI_LOG_PROVIDER:-unknown}-${_CASTAI_LOG_NAME:-unknown}"

  # LOG_LEVEL_INFO=2, LOG_LEVEL_ERROR=4
  if [[ "${exit_code:-0}" -eq 0 ]]; then
    log_level=2
  else
    log_level=4
  fi

  metadata=$(_collect_metadata 2>/dev/null) || metadata="{}"

  # Process line by line, accumulate into chunks
  chunk=""
  while IFS= read -r line || [[ -n "${line:-}" ]]; do
    # If adding this line would exceed max size, send current chunk first
    if [[ -n "$chunk" ]] && [[ $((${#chunk} + ${#line} + 1)) -gt $max_chunk_size ]]; then
      chunk_num=$((chunk_num + 1))
      _send_log_chunk "$chunk" "$chunk_num" "$component" "$log_level" "$exit_code" "$metadata"
      chunk=""
    fi

    # Add line to chunk
    if [[ -n "$chunk" ]]; then
      chunk+=$'\n'"$line"
    else
      chunk="$line"
    fi
  done <<<"$logs_content"

  # Send remaining chunk
  if [[ -n "$chunk" ]]; then
    chunk_num=$((chunk_num + 1))
    _send_log_chunk "$chunk" "$chunk_num" "$component" "$log_level" "$exit_code" "$metadata"
  fi

  return 0
}

_send_log_chunk() {
  local chunk_content="${1:-}"
  local chunk_index="${2:-0}"
  local component="${3:-}"
  local log_level="${4:-2}"
  local exit_code="${5:-0}"
  local metadata="${6:-{\}}"
  local timestamp=""
  local payload=""

  [[ -z "$chunk_content" ]] && return 0

  # Strip ANSI escape sequences and encode as a JSON string
  local encoded_message
  encoded_message=$(printf '%s' "$chunk_content" | jq -Rs 'gsub("\u001b\\[[0-9;]*[a-zA-Z]"; "")' 2>/dev/null) || return 0

  # Skip sending if timestamp calculation fails
  timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S.000Z" 2>/dev/null) || return 0
  [[ -z "$timestamp" ]] && return 0

  payload=$(jq -n \
    --arg version "${_CASTAI_LOG_VERSION:-unknown}" \
    --argjson level "$log_level" \
    --arg time "$timestamp" \
    --argjson message "$encoded_message" \
    --arg script_name "${_CASTAI_LOG_NAME:-unknown}" \
    --arg provider "${_CASTAI_LOG_PROVIDER:-unknown}" \
    --arg exit_code "$exit_code" \
    --arg chunk_num "$chunk_index" \
    --argjson metadata "$metadata" \
    '{
        version: $version,
        entries: [{
          level: $level,
          time: $time,
          message: $message,
          fields: ({
            script_name: $script_name,
            provider: $provider,
            exit_code: $exit_code,
            chunk: $chunk_num
          } + $metadata)
        }]
      }' 2>/dev/null) || return 0

  curl -sS --max-time 30 -X POST \
    -H "Content-Type: application/json" \
    -H "X-API-Key: ${CASTAI_API_TOKEN:-}" \
    -d "$payload" \
    "${CASTAI_API_URL:-}/v1/clusters/${CASTAI_CLUSTER_ID:-}/components/$component/logs" \
    >/dev/null 2>&1 || true
}

_collect_metadata() {
  local m="{}"
  command -v kubectl &>/dev/null && m=$(echo "$m" | jq --arg v "$(kubectl version --client -o json 2>/dev/null | jq -r '.clientVersion.gitVersion' 2>/dev/null || echo unknown)" '. + {kubectl: $v}')
  command -v helm &>/dev/null && m=$(echo "$m" | jq --arg v "$(helm version --short 2>/dev/null || echo unknown)" '. + {helm: $v}')
  command -v aws &>/dev/null && m=$(echo "$m" | jq --arg v "$(aws --version 2>&1 | cut -d' ' -f1 || echo unknown)" '. + {aws: $v}')
  command -v gcloud &>/dev/null && m=$(echo "$m" | jq --arg v "$(gcloud version 2>/dev/null | head -1 | cut -d' ' -f4 || echo unknown)" '. + {gcloud: $v}')
  command -v az &>/dev/null && m=$(echo "$m" | jq --arg v "$(az version 2>/dev/null | jq -r '."azure-cli"' || echo unknown)" '. + {az: $v}')
  echo "$m"
}
setup_log_collector "connect-and-enable-sh" "${PROVIDER:-unknown}" "09128cb7"

# Global constants
CONFIG_MAP_NAME="castai-agent-metadata"
CLUSTER_ID_JSON_PATH='{.data.CLUSTER_ID}'

# Check expected env vars from user and check if required tools are available
if [ -z "${PROVIDER-}" ]; then
  echo "PROVIDER variable was not provided"
  exit 1
fi

case "$PROVIDER" in
gke | eks | aks)
  echo "Using provider: $PROVIDER"
  ;;
*)
  echo "Error: invalid PROVIDER value '$PROVIDER'. Valid values are: gke, eks, aks"
  exit 1
  ;;
esac

if [ -z "${CASTAI_API_TOKEN-}" ] || [ -z "${CASTAI_API_URL-}" ] || [ -z "${CREDENTIALS_SCRIPT_API_TOKEN-}" ]; then
  echo "CASTAI_API_TOKEN, CASTAI_API_URL or CREDENTIALS_SCRIPT_API_TOKEN variables were not provided"
  exit 1
fi

if ! [ -x "$(command -v kubectl)" ]; then
  echo "Error: kubectl is not installed. (kubectl and helm are required to install components)"
  exit 1
fi

if ! [ -x "$(command -v helm)" ]; then
  echo "Error: helm is not installed. (kubectl and helm are required to install components)"
  exit 1
fi

HELM_VERSION_OUTPUT="$(helm version --template "{{.Version}}")"
HELM_VERSION="${HELM_VERSION_OUTPUT#[vV]}"
HELM_VERSION_MAJOR="${HELM_VERSION%%.*}"
HELM_VERSION_MINOR_PATCH="${HELM_VERSION#*.}"
HELM_VERSION_MINOR="${HELM_VERSION_MINOR_PATCH%%.*}"

if [ $HELM_VERSION_MAJOR -lt 3 ] || { [ $HELM_VERSION_MAJOR -eq 3 ] && [ $HELM_VERSION_MINOR -lt 14 ]; }; then
  echo "Helm version 3.14.0 or higher is required, but current version is ${HELM_VERSION}"
  exit 1
fi

# Helm 4 defaults to Server Side Apply (a k8s feature), which fails due to conflicts in managedFields with kubectl client-side apply.
# Falling back to --server-side=false avoids conflicts and fixed phase2 onboarding.
# The conflicts could alternatively be resolved with --force-conflicts, but that doesn't work because
# spot-handler installation overwrites container.env settings from valueFrom to an explicit value by setting
# valueFrom: null. Server-side apply ignores null values and sends the server an updated view where valueFrom: null
# is absent, causing the update to fail since both an explicit value and valueFrom cannot be set simultaneously.
HELM_SERVERSIDE_APPLY=""
HELM_ALL_STATES="--all"
if [ "$HELM_VERSION_MAJOR" -ge 4 ] 2>/dev/null; then
  HELM_SERVERSIDE_APPLY="--server-side=false"
  # Helm 4 lists all release states by default, --all flag no longer exists
  HELM_ALL_STATES=""
fi

if ! [ -x "$(command -v jq)" ]; then
  echo "Error: jq is not installed"
  exit 1
fi

# Trace kubectl context that will be used
kctl_ctx=$(kubectl config current-context)
echo "Current kubectl context: $kctl_ctx"

case $PROVIDER in
gke)
  CLUSTER_NAME_KUBECONTEXT=$(kubectl config view --minify -o jsonpath='{.contexts[0].context.cluster}' | cut -d'_' -f4-)
  ;;
eks)
  # Need to accommodate for ARN and eksctl formats:
  # - arn:aws:eks:<region>:<account>:cluster/<cluster-name>
  # - <cluster-name>.<region>.eksctl.io
  # Leveraging that <cluster-name> can't contain '.': https://docs.aws.amazon.com/eks/latest/APIReference/API_CreateCluster.html#API_CreateCluster_RequestSyntax
  EKS_CLUSTER_REF=$(kubectl config view --minify -o jsonpath='{.contexts[0].context.cluster}')
  CLUSTER_NAME_KUBECONTEXT=$(echo "$EKS_CLUSTER_REF" | cut -d'/' -f2- | cut -d'.' -f1)

  # Extract EKS region and account ID to avoid IMDS dependency at agent startup.
  # AWS CLI format: arn:aws:eks:<region>:<account>:cluster/<name>
  # eksctl format:  <name>.<region>.eksctl.io
  EKS_REGION=""
  EKS_ACCOUNT_ID=""
  if echo "$EKS_CLUSTER_REF" | grep -q "^arn:"; then
    EKS_REGION=$(echo "$EKS_CLUSTER_REF" | cut -d: -f4)
    EKS_ACCOUNT_ID=$(echo "$EKS_CLUSTER_REF" | cut -d: -f5)
  elif echo "$EKS_CLUSTER_REF" | grep -q '\.eksctl\.io$'; then
    EKS_REGION=$(echo "$EKS_CLUSTER_REF" | cut -d. -f2)
    EKS_ACCOUNT_ID=$(aws sts get-caller-identity --query 'Account' --output text --no-cli-pager --region "$EKS_REGION" 2>/dev/null || true)
  fi

  if [ -n "$EKS_REGION" ] && [ -n "$EKS_ACCOUNT_ID" ]; then
    echo "EKS Region: $EKS_REGION"
    echo "EKS Account ID: $EKS_ACCOUNT_ID"
  else
    echo "Warning: Could not extract EKS region/account from kubeconfig. Agent will use IMDS discovery."
  fi
  ;;
aks)
  CLUSTER_NAME_KUBECONTEXT=$(kubectl config view --minify -o jsonpath='{.contexts[0].context.cluster}')
  ;;
esac

if [ -n "$CLUSTER_NAME_KUBECONTEXT" ]; then
  echo "Cluster name from kubecontext: $CLUSTER_NAME_KUBECONTEXT"
else
  echo "Error: could not retrieve cluster name from kubecontext"
  exit 1
fi

# Check if cluster name matches expected CLUSTER_NAME if it was provided
if [ -n "${CLUSTER_NAME-}" ]; then
  echo "Checking if cluster name matches expected: $CLUSTER_NAME"

  if [ -n "$CLUSTER_NAME_KUBECONTEXT" ] && [ "$CLUSTER_NAME_KUBECONTEXT" != "$CLUSTER_NAME" ]; then
    echo "Error: cluster name mismatch. Expected: $CLUSTER_NAME, Actual: $CLUSTER_NAME_KUBECONTEXT"
    exit 1
  fi
fi

export CLUSTER_NAME="$CLUSTER_NAME_KUBECONTEXT"

if ! kubectl get namespace castai-agent >/dev/null 2>&1; then
  echo "castai-agent namespace not found; cleaning up leftover cluster-scoped resources from any prior onboarding..."
  kubectl delete clusterrole \
    castai-agent \
    castai-aws-node \
    castai-aws-node-extra \
    castai-cluster-controller \
    castai-cluster-controller-ext \
    castai-evictor \
    castai-evictor-ext \
    castai-live-controller \
    castai-live-daemon \
    castai-pod-pinner \
    castai-pod-pinner-ext \
    castai-spot-handler \
    castai-spot-handler-phase2 \
    castai-kvisor \
    castai-kvisor-controller \
    castai-pod-mutator \
    castai-workload-autoscaler \
    castai-workload-autoscaler-exporter \
    castai-workload-autoscaler-exporter-prometheus \
    --ignore-not-found

  kubectl delete clusterrolebinding \
    castai-agent \
    castai-aws-node \
    castai-aws-node-extra \
    castai-cluster-controller \
    castai-cluster-controller-ext \
    castai-evictor \
    castai-evictor-ext \
    castai-live-controller \
    castai-live-daemon \
    castai-pod-pinner \
    castai-pod-pinner-ext \
    castai-spot-handler \
    castai-spot-handler-phase2 \
    castai-kvisor \
    castai-kvisor-controller \
    castai-pod-mutator \
    castai-workload-autoscaler \
    castai-workload-autoscaler-exporter \
    castai-workload-autoscaler-exporter-prometheus \
    --ignore-not-found

  kubectl delete role castai-agent -n kube-system --ignore-not-found

  kubectl delete rolebinding castai-agent -n kube-system --ignore-not-found

  kubectl delete priorityclass castai-live-daemon-priority --ignore-not-found

  (kubectl get recommendations.autoscaling.cast.ai --all-namespaces \
    -o jsonpath='{range .items[?(@.metadata.finalizers)]}{.metadata.namespace}{" "}{.metadata.name}{"\n"}{end}' 2>/dev/null || true) |
    while read -r ns name; do
      [ -z "$ns" ] && continue
      kubectl patch recommendation "$name" -n "$ns" \
        --type='json' \
        -p='[{"op":"remove", "path":"/metadata/finalizers"}]' 2>/dev/null || true
    done

  kubectl delete crd \
    migrations.live.cast.ai \
    podmutations.pod-mutations.cast.ai \
    custommetricsexporterconfigs.autoscaling.cast.ai \
    recommendations.autoscaling.cast.ai \
    gpurecommendations.autoscaling.cast.ai \
    --ignore-not-found

  kubectl delete mutatingwebhookconfiguration \
    castai-mutate-endpointslice \
    castai-mutate-vpc-cni-daemonset \
    castai-pod-mutator \
    castai-pod-pinner \
    castai-workload-autoscaler \
    --ignore-not-found

  kubectl delete validatingwebhookconfiguration \
    castai-validate-migration \
    vpodmutation.cast.ai \
    --ignore-not-found
fi

# Add CastAI Helm repository and install an agent from it
echo "Adding cast-ai helm charts."
helm repo add castai-helm https://castai.github.io/helm-charts
helm repo update castai-helm
echo "Finished adding cast-ai helm charts."

# If umbrella mode is requested but a standalone castai-agent release already exists,
# fall back to individual charts onboarding to avoid conflicts with the umbrella's
# embedded castai-agent sub-chart.
if [[ "${INSTALL_UMBRELLA-}" == "true" ]]; then
  if ! agent_releases=$(helm list $HELM_ALL_STATES -n castai-agent -f "^castai-agent$" -o json); then
    echo "Error: failed to check for existing castai-agent release."
    exit 1
  fi
  if [ "$(echo "$agent_releases" | jq 'length')" -gt 0 ]; then
    echo "Standalone castai-agent release detected. Falling back to individual charts onboarding."
    INSTALL_UMBRELLA="false"
  fi
fi

# If umbrella mode is still requested, also check for a castai-agent deployment that
# exists but is not linked to the umbrella release (i.e. missing the helm instance label
# "castai"). Such a deployment was installed outside the umbrella chart and would
# conflict with the umbrella's embedded castai-agent sub-chart.
if [[ "${INSTALL_UMBRELLA-}" == "true" ]]; then
  if kubectl get deployment castai-agent -n castai-agent >/dev/null 2>&1; then
    agent_instance_label=$(kubectl get deployment castai-agent -n castai-agent -o jsonpath='{.metadata.labels.app\.kubernetes\.io/instance}' 2>/dev/null || true)
    if [ "$agent_instance_label" != "castai" ]; then
      echo "castai-agent deployment exists but is not linked to umbrella release (instance label: '${agent_instance_label}'). Falling back to individual charts onboarding."
      INSTALL_UMBRELLA="false"
    fi
  fi
fi

# If umbrella mode is not requested but an umbrella release already exists,
# keep using the umbrella flow to avoid conflicts between individual charts
# and the existing umbrella release.
if [[ "${INSTALL_UMBRELLA-}" != "true" ]]; then
  if ! umbrella_releases=$(helm list $HELM_ALL_STATES -n castai-agent -f "^castai$" -o json); then
    echo "Error: failed to check for existing umbrella release."
    exit 1
  fi
  if [ "$(echo "$umbrella_releases" | jq 'length')" -gt 0 ]; then
    echo "Umbrella release detected. Keeping umbrella onboarding flow."
    INSTALL_UMBRELLA="true"
  fi
fi

if [[ "${INSTALL_UMBRELLA-}" == "true" ]]; then
  # Use helm list with JSON output to reliably distinguish "release not found"
  # (empty array, exit 0) from actual errors (non-zero exit).
  if ! existing_releases=$(helm list $HELM_ALL_STATES -n castai-agent -f "^castai$" -o json); then
    echo "Error: failed to check for existing umbrella release."
    exit 1
  fi
  if [ "$existing_releases" != "[]" ]; then
    echo "Umbrella release already exists, skipping phase 1 install."
  else
    # Umbrella path: install the castai umbrella chart in readonly mode with only
    # castai-agent enabled. The readonly tag also activates castai-spot-handler,
    # castai-kvisor, and gpu-metrics-exporter by default — disable them here so
    # phase 1 only brings up the agent. Phase 2 will upgrade to full mode and
    # enable the appropriate components based on INSTALL_* vars.
    echo "Installing castai umbrella chart in readonly mode."
    EKS_HELM_SETS=""
    if [ "$PROVIDER" = "eks" ] && [ -n "${EKS_REGION-}" ] && [ -n "${EKS_ACCOUNT_ID-}" ]; then
      EKS_HELM_SETS="--set autoscaler.castai-agent.additionalEnv.EKS_REGION=$EKS_REGION --set autoscaler.castai-agent.additionalEnv.EKS_ACCOUNT_ID=$EKS_ACCOUNT_ID --set autoscaler.castai-agent.additionalEnv.EKS_CLUSTER_NAME=$CLUSTER_NAME"
    fi
    helm upgrade -i castai castai-helm/castai -n castai-agent $HELM_SERVERSIDE_APPLY \
      --set global.castai.apiKey="$CASTAI_API_TOKEN" \
      --set global.castai.apiURL="$CASTAI_API_URL" \
      --set global.castai.provider="$PROVIDER" \
      --set tags.readonly=true \
      --set autoscaler.castai-spot-handler.enabled=false \
      --set autoscaler.castai-kvisor.enabled=false \
      --set autoscaler.gpu-metrics-exporter.enabled=false \
      $EKS_HELM_SETS \
      --create-namespace
    echo "Finished installing castai umbrella chart."
  fi
else
  # Standalone path: install castai-agent chart only.
  # Phase 2 will install individual component charts.

  # Preserve createNamespace=true if the namespace was originally created by this Helm release.
  # Changing it from true to false on upgrade would cause Helm to delete the namespace.
  CREATE_NAMESPACE=false
  if kubectl get namespace castai-agent >/dev/null 2>&1; then
    ns_release_name=$(kubectl get namespace castai-agent -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-name}' 2>/dev/null || true)
    ns_release_namespace=$(kubectl get namespace castai-agent -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-namespace}' 2>/dev/null || true)
    if [ "$ns_release_name" = "castai-agent" ] && [ "$ns_release_namespace" = "castai-agent" ]; then
      CREATE_NAMESPACE=true
    fi
  fi

  echo "Installing castai-agent (createNamespace=$CREATE_NAMESPACE)."
  EKS_HELM_SETS=""
  if [ "$PROVIDER" = "eks" ] && [ -n "${EKS_REGION-}" ] && [ -n "${EKS_ACCOUNT_ID-}" ]; then
    EKS_HELM_SETS="--set additionalEnv.EKS_REGION=$EKS_REGION --set additionalEnv.EKS_ACCOUNT_ID=$EKS_ACCOUNT_ID --set additionalEnv.EKS_CLUSTER_NAME=$CLUSTER_NAME"
  fi
  helm upgrade -i castai-agent castai-helm/castai-agent -n castai-agent $HELM_SERVERSIDE_APPLY \
    --set apiKey="$CASTAI_API_TOKEN" \
    --set apiURL="$CASTAI_API_URL" \
    --set provider="$PROVIDER" \
    --set metadataStore.enabled="true" \
    --set metadataStore.configMapName="$CONFIG_MAP_NAME" \
    --set replicaCount=1 \
    --set createNamespace="$CREATE_NAMESPACE" \
    $EKS_HELM_SETS \
    --create-namespace
  echo "Finished installing castai-agent."
fi

# Wait for agent is ready by checking if it created a config map
while ! kubectl get configmap $CONFIG_MAP_NAME --namespace castai-agent -o name >/dev/null 2>&1; do
  echo "Waiting for castai-agent to be ready."
  sleep 5
done

while [[ -z $(kubectl get configmap castai-agent-metadata -n castai-agent -o jsonpath='{.data.CLUSTER_ID}') ]]; do
  echo "Waiting for castai-agent to populate configmap with cluster metadata..."
  sleep 5
done
echo "castai-agent is ready."

# Retrieve Cluster ID from agent's config map
CASTAI_CLUSTER_ID=$(kubectl get configmap $CONFIG_MAP_NAME -n castai-agent -o jsonpath=$CLUSTER_ID_JSON_PATH)
if [ -z "$CASTAI_CLUSTER_ID" ]; then
  echo "Error while getting CASTAI_CLUSTER_ID"
  exit 1
fi

# Convert environment variables to URL query string parameters
query_params=""

# Helper function to add query parameter
add_query_param() {
  local param_name="$1"
  local env_var_name="$2"
  local env_value="${!env_var_name-}"

  if [ -n "$env_value" ]; then
    if [ "$env_value" = "true" ]; then
      param_value="true"
    else
      param_value="false"
    fi
  else
    param_value="false"
  fi

  if [ -z "$query_params" ]; then
    query_params="$param_name=$param_value"
  else
    query_params="$query_params&$param_name=$param_value"
  fi
}

# Map environment variables to query parameters
add_query_param "nvidiaDevicePlugin" "NVIDIA_DEVICE_PLUGIN"
add_query_param "installSecurityAgent" "INSTALL_SECURITY_AGENT"
add_query_param "installSecurityImageScanning" "INSTALL_SECURITY_IMAGE_SCANNING"
add_query_param "installSecurityCompliance" "INSTALL_SECURITY_COMPLIANCE"
add_query_param "installAutoscalerAgent" "INSTALL_AUTOSCALER"
add_query_param "installGpuMetricsExporter" "INSTALL_GPU_METRICS_EXPORTER"
add_query_param "installAiOptimizerProxy" "INSTALL_AI_OPTIMIZER_PROXY"
add_query_param "gcpSaImpersonate" "GCP_SA_IMPERSONATE"
add_query_param "installNetflowExporter" "INSTALL_NETFLOW_EXPORTER"
add_query_param "installWorkloadAutoscaler" "INSTALL_WORKLOAD_AUTOSCALER"
add_query_param "installPodMutator" "INSTALL_POD_MUTATOR"
add_query_param "installOmni" "INSTALL_OMNI"
add_query_param "installUmbrella" "INSTALL_UMBRELLA"

# Construct the URL with query parameters
base_url="$CASTAI_API_URL/v1/kubernetes/external-clusters/$CASTAI_CLUSTER_ID/credentials-script"
if [ -n "$query_params" ]; then
  api_url_with_params="$base_url?$query_params"
else
  api_url_with_params="$base_url"
fi

# Get and execute a command for onboarding
echo "Getting a onboarding command for cluster $CASTAI_CLUSTER_ID."
response=$(curl -sSL --retry 5 -X 'GET' \
  -H 'Accept: application/json' \
  ${CASTAI_TRACKING_ID:+-H "X-Tracking-ID: $CASTAI_TRACKING_ID"} \
  -H "X-API-Key: $CREDENTIALS_SCRIPT_API_TOKEN" \
  "$api_url_with_params")

script=$(echo "$response" | jq -r .script)
if [ -z "$script" ]; then
  echo "Error getting onboarding script: $response"
  exit 1
fi

if [[ "${CUSTOMER_IAM_DISCOVERY_ONLY:-false}" == "true" ]]; then
  generated_cluster_token=$(printf '%s' "$script" | awk '{
    for (i = 1; i <= NF; i++) {
      if ($i ~ /^CASTAI_API_TOKEN=/) {
        sub(/^CASTAI_API_TOKEN=/, "", $i)
        print $i
        exit
      }
    }
  }')
  if [[ -z "$generated_cluster_token" ]]; then
    echo "Error: generated credentials wrapper did not contain a CAST cluster token"
    exit 1
  fi
  discovery_response=$(curl -fsSL -H "X-API-Key: $generated_cluster_token" "$CASTAI_API_URL/v1/kubernetes/external-clusters/$CASTAI_CLUSTER_ID/assume-role-user")
  unset generated_cluster_token
  discovery_principal=$(printf '%s' "$discovery_response" | jq -r '.arn')
  if [[ -z "$discovery_principal" || "$discovery_principal" == "null" ]]; then
    echo "Error: CAST did not return a cluster-specific AWS principal"
    exit 1
  fi
  echo "Discovery completed. Give these values to the security team:"
  echo "CASTAI_CLUSTER_ID=$CASTAI_CLUSTER_ID"
  echo "CASTAI_AWS_PRINCIPAL_ARN=$discovery_principal"
  echo "No EKS IAM onboarding or full-mode Helm installation was performed."
  exit 0
fi

echo "Starting customer-managed-IAM onboarding script."
: "${CUSTOM_EKS_ONBOARDING_SCRIPT:?CUSTOM_EKS_ONBOARDING_SCRIPT is required}"
if [[ "$PROVIDER" != "eks" ]]; then
  echo "Error: customer-managed-IAM patch supports EKS only"
  exit 1
fi
if [[ ! -r "$CUSTOM_EKS_ONBOARDING_SCRIPT" ]]; then
  echo "Error: patched EKS script is not readable: $CUSTOM_EKS_ONBOARDING_SCRIPT"
  exit 1
fi

quoted_custom_script=$(printf '%q' "$CUSTOM_EKS_ONBOARDING_SCRIPT")
patched_wrapper=$(printf '%s' "$script" | sed -E 's#/bin/bash -c "\$\(curl[^)]*https://api\.cast\.ai/v1/scripts/eks/onboarding\.sh[^)]*\)"#/bin/bash '"$quoted_custom_script"'#')
if [[ "$patched_wrapper" == *"/v1/scripts/eks/onboarding.sh"* ]]; then
  echo "Error: generated credentials wrapper format changed; refusing remote EKS script execution"
  exit 1
fi
bash -c "$patched_wrapper"
