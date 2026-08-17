#!/bin/bash
# CUSTOMER-MANAGED IAM PATCH
# Upstream SHA-256: 61dfa34f66ad3b1142d2333966b393d9816a658093562dbf3d2c607918914a8e
# Generated deterministically by scripts/build_customer_managed_iam_legacy.mjs
# IAM resources are validated read-only and never reconciled by this script.
set -eE
trap 'echo "ERROR: Script failed at line $LINENO: $BASH_COMMAND" >&2' ERR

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
setup_log_collector "onboarding-sh" "eks" "09128cb7"

export AWS_PAGER=""

is_true() {
  [[ "$(echo "$1" | tr '[:upper:]' '[:lower:]')" == "true" ]]
}

CASTAI_API_URL="${CASTAI_API_URL:-https://api.cast.ai}"
CASTAI_GRPC_URL="${CASTAI_GRPC_URL:-grpc.cast.ai:443}"
CASTAI_API_GRPC_URL="${CASTAI_API_GRPC_URL:-api-grpc.cast.ai:443}"
CASTAI_KVISOR_GRPC_URL="${CASTAI_KVISOR_GRPC_URL:-kvisor.prod-master.cast.ai:443}"
COPY_EXTENDED_POLICIES="${COPY_EXTENDED_POLICIES:-true}"

if ! [ -x "$(command -v kubectl)" ]; then
	echo "Error: kubectl is not installed. (kubectl and helm are required to install castai-cluster-controller)"
	exit 1
fi

kubectl get namespace castai-agent >/dev/null 2>&1
if [ $? -eq 1 ]; then
	echo "Cast AI namespace not found. Please run phase1 of the onboarding script first."
	exit 1
fi

if [ -z $CLUSTER_NAME ]; then
	echo "CLUSTER_NAME environment variable was not provided"
	exit 1
fi

if [ -z $REGION ]; then
	echo "REGION environment variable was not provided"
	exit 1
fi

if [ -z $CASTAI_API_TOKEN ] || [ -z $CASTAI_API_URL ] || [ -z $CASTAI_CLUSTER_ID ]; then
	echo "CASTAI_API_TOKEN, CASTAI_API_URL or CASTAI_CLUSTER_ID variables were not provided"
	exit 1
fi

if ! [ -x "$(command -v aws)" ]; then
	echo "Error: aws cli is not installed"
	exit 1
fi

if ! [ -x "$(command -v jq)" ]; then
	echo "Error: jq is not installed"
	exit 1
fi

if ! [ -x "$(command -v helm)" ]; then
	echo "Error: helm is not installed. (kubectl and helm are required to install castai-cluster-controller)"
	exit 1
fi

# Helm 4 defaults to Server Side Apply (a k8s feature), which fails due to conflicts in managedFields with kubectl client-side apply.
# Falling back to --server-side=false avoids conflicts and fixed phase2 onboarding.
# The conflicts could alternatively be resolved with --force-conflicts, but that doesn't work because
# spot-handler installation overwrites container.env settings from valueFrom to an explicit value by setting
# valueFrom: null. Server-side apply ignores null values and sends the server an updated view where valueFrom: null
# is absent, causing the update to fail since both an explicit value and valueFrom cannot be set simultaneously.
HELM_SERVERSIDE_APPLY=""
HELM_MAJOR_VERSION=$(helm version --short | grep -oE '^v[0-9]+' | tr -d 'v')
if [ "$HELM_MAJOR_VERSION" -ge 4 ] 2>/dev/null; then
  HELM_SERVERSIDE_APPLY="--server-side=false"
fi

if ! [ -x "$(command -v yq)" ]; then
	echo "Error: yq is not installed"
	exit 1
fi

function wait_for_component() {
  local resource_name=$1
  local namespace=${2:-castai-agent}
  local timeout=${3:-300} # Default 5 minutes
  local interval=${4:-5}  # Default check every 5 seconds

  echo "Waiting for ${resource_name} to be ready (timeout: ${timeout}s)..."

  local elapsed=0
  local current_version=""

  while [ $elapsed -lt $timeout ]; do
    current_version=$(kubectl get component "$resource_name" -n "$namespace" -o jsonpath='{.status.currentVersion}' 2>/dev/null || true)
    target_version=$(kubectl get component "$resource_name" -n "$namespace" -o jsonpath='{.spec.version}' 2>/dev/null || true)

    if [ -n "$current_version" ] && [ "$current_version" = "$target_version" ]; then
      echo "${resource_name} ready with version $current_version"
      return 0
    fi

    echo "  Waiting... (${elapsed}s elapsed)"
    sleep $interval
    elapsed=$((elapsed + interval))
  done

  # Timeout reached
  echo "Something went wrong while installing ${resource_name}, please try again."
  echo "Run the command 'kubectl logs -n castai-agent deployment/castware-operator --tail=100 | grep ${resource_name}' for more information.  If issue persists please notify CAST AI team"
  exit 1
}

create_security_group() {
	SG_NAME="cast-${CLUSTER_NAME}-cluster/CastNodeSecurityGroup"
	SG_ID=$(aws ec2 describe-security-groups --filters Name=vpc-id,Values=$CLUSTER_VPC Name=group-name,Values=$SG_NAME --region $REGION --query "SecurityGroups[*].GroupId" --output text)

	if [ -z $SG_ID ]; then
		echo "Creating new security group: '$SG_NAME'"
		SG_DESCRIPTION="CAST AI created security group that allows communication between CAST AI nodes"
		SG_TAGS="ResourceType=security-group,Tags=[{Key=Name,Value=${SG_NAME}},{Key=cast:cluster-id,Value=${CASTAI_CLUSTER_ID}}]"
		SG_ID=$(aws ec2 create-security-group --group-name $SG_NAME --description "${SG_DESCRIPTION}" --tag-specifications "${SG_TAGS}" --vpc-id $CLUSTER_VPC --region $REGION --output text --query 'GroupId')
	else
		echo "Security group already exists: '$SG_NAME'"
	fi

	# Add ingress and egress rules, ignore errors if rules already exist.
	aws ec2 authorize-security-group-egress --group-id $SG_ID --region $REGION --protocol -1 --port all >>/dev/null || true
	aws ec2 authorize-security-group-ingress --group-id $SG_ID --region $REGION --protocol -1 --port all --source-group $SG_ID >>/dev/null || true
}

json_equal() {
    if diff -q <(jq --sort-keys . <<< "$1") <(jq --sort-keys . <<< "$2") >>/dev/null 2>&1; then
        return 0
    else
        return 1
    fi
}

function validate_aws_permissions() {
  REQUIRED_ACTIONS=("$@")

  if [[ ${#REQUIRED_ACTIONS[@]} -eq 0 ]]; then
    return 0
  fi

  local caller_identity
  caller_identity=$(aws sts get-caller-identity --output json 2>/dev/null)
  if [[ -z "$caller_identity" ]]; then
    echo "[FAIL] No active AWS credentials. Run: aws configure"
    return 1
  fi

  local caller_arn
  caller_arn=$(echo "$caller_identity" | jq -r '.Arn')
  echo ""
  echo "Authenticated as $caller_arn"

  # Resolve the IAM principal ARN for simulate-principal-policy.
  # sts get-caller-identity can return four ARN formats:
  #   arn:aws:iam::ACCOUNT:root                              -> skip (root has all permissions)
  #   arn:aws:iam::ACCOUNT:user/USERNAME                     -> use as-is
  #   arn:aws:sts::ACCOUNT:assumed-role/ROLE_NAME/SESSION    -> convert to arn:aws:iam::ACCOUNT:role/ROLE_NAME
  #   arn:aws:sts::ACCOUNT:federated-user/USERNAME           -> skip (cannot resolve underlying IAM principal)
  local policy_source_arn
  if [[ "$caller_arn" == *":root" ]]; then
    echo "Running as root account, skipping permission checks."
    return 0
  elif [[ "$caller_arn" == *":user/"* ]]; then
    policy_source_arn="$caller_arn"
  elif [[ "$caller_arn" == *":assumed-role/"* ]]; then
    # Extract partition, account, and role name to construct the IAM role ARN.
    local arn_partition arn_account arn_role_name
    arn_partition=$(echo "$caller_arn" | cut -d: -f2)
    arn_account=$(echo "$caller_arn" | cut -d: -f5)
    arn_role_name=$(echo "$caller_arn" | cut -d: -f6 | cut -d/ -f2)
    policy_source_arn="arn:${arn_partition}:iam::${arn_account}:role/${arn_role_name}"
    echo "Resolved assumed role to $policy_source_arn"
  elif [[ "$caller_arn" == *":federated-user/"* ]]; then
    echo "[WARN] Federated user detected. Permission preflight checks via simulate-principal-policyis not supported for federated identities — skipping."
    return 0
  else
    echo "[WARN] Unrecognized ARN format: $caller_arn. Skipping permission checks."
    return 0
  fi

  # Deduplicate actions
  local unique_actions
  unique_actions=($(printf '%s\n' "${REQUIRED_ACTIONS[@]}" | sort -u))

  local response
  local simulate_exit_code=0
  response=$(aws iam simulate-principal-policy \
    --policy-source-arn "$policy_source_arn" \
    --action-names "${unique_actions[@]}" \
    --output json 2>&1) || simulate_exit_code=$?

  if [[ $simulate_exit_code -ne 0 ]]; then
    if [[ "$response" == *"SimulatePrincipalPolicy"* ]]; then
      echo "[WARN] Caller lacks iam:SimulatePrincipalPolicy permission. Skipping permission preflight checks."
      return 0
    fi
    echo "[FAIL] Could not simulate IAM policies."
    echo "Details: $response"
    return 1
  fi

  local missing=()
  for action in "${unique_actions[@]}"; do
    local decision
    decision=$(echo "$response" | jq -r --arg action "$action" '.EvaluationResults[] | select(.EvalActionName == $action) | .EvalDecision')
    if [[ "$decision" != "allowed" ]]; then
      echo "[FAIL] $action (decision: ${decision:-unknown})"
      missing+=("$action")
    fi
  done

  # --- Summary ---

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "RESULT: FAIL - missing permissions. See above."
    return 1
  else
    echo "Validated $policy_source_arn permisssions."
    return 0
  fi
}

function enable_base_components() {
  if is_true "$INSTALL_OPERATOR"; then
    if ! helm search repo castai-helm | grep -q "castware-operator"; then
      echo "Error: Chart 'castware-operator' not found in repository 'castai-helm'"
      exit 1
    fi
    echo "Installing castware-operator."
    helm upgrade -i castware-operator castai-helm/castware-operator -n castai-agent --atomic \
      --set apiKeySecret.apiKey="$CASTAI_API_TOKEN" \
      --set defaultCluster.terraform=false \
      --set defaultCluster.provider="eks" \
      --set defaultCluster.api.apiUrl="$CASTAI_API_URL" \
      --set defaultCluster.migrationMode=autoUpgrade \
      --set defaultComponents.enabled=false \
      --set extendedPermissions=true

    # Wait for agent migration and upgrade
    wait_for_component "castai-agent"

    echo "Finished installing castware-operator."
  elif is_true "$OPERATOR_MANAGED"; then
    echo "Enabling extended permissions for castware-operator."
    helm upgrade castware-operator castai-helm/castware-operator -n castai-agent --atomic \
      --set apiKeySecret.apiKey="$CASTAI_API_TOKEN" \
      --set extendedPermissions="true" \
      --reset-then-reuse-values
    echo "Extended permissions for castware-operator enabled."
  fi


  if is_true "$INSTALL_CLUSTER_CONTROLLER"; then
    echo "Installing castai-cluster-controller."
    if is_true "$OPERATOR_MANAGED" || is_true "$INSTALL_OPERATOR"; then
      echo "With operator."
      if kubectl apply -f - <<EOF
apiVersion: castware.cast.ai/v1alpha1
kind: Component
metadata:
  name: cluster-controller
  namespace: castai-agent
spec:
  cluster: castai
  component: cluster-controller
  enabled: true
  values:
    autoscaling:
      enabled: $(is_true "${INSTALL_AUTOSCALER}" && echo "true" || echo "false")
EOF
      then
        echo "Successfully installed cluster-controller custom resource."
      else
        echo "Failed to install cluster-controller custom resource."
        exit 1
      fi

      wait_for_component "cluster-controller"
    else
      echo -e "\033[92mWithout operator.\033[0m"
      helm upgrade -i cluster-controller castai-helm/castai-cluster-controller -n castai-agent \
        --set castai.apiKey="$CASTAI_API_TOKEN" \
        --set castai.apiURL="$CASTAI_API_URL" \
        --set castai.clusterID="$CASTAI_CLUSTER_ID" \
        --set autoscaling.enabled="$INSTALL_AUTOSCALER"
    fi
    echo "Finished installing castai-cluster-controller."
  fi
  echo "Installing castai-spot-handler."

  if is_true "$OPERATOR_MANAGED" || is_true "$INSTALL_OPERATOR"; then
    echo "With operator."
    if kubectl apply -f - <<EOF
apiVersion: castware.cast.ai/v1alpha1
kind: Component
metadata:
  name: spot-handler
  namespace: castai-agent
spec:
  cluster: castai
  component: spot-handler
  enabled: true
  values:
    autoscaling:
      enabled: $(is_true "${INSTALL_AUTOSCALER}" && echo "true" || echo "false")
EOF
    then
      echo "Successfully installed spot-handler custom resource."
    else
      echo "Failed to install spot-handler custom resource."
      exit 1
    fi
    wait_for_component "spot-handler"
  else
    echo -e "\033[92mWithout operator.\033[0m"

    # Script is opinionated and always sets clusterID on all components. As the references are mutually exclusive, we reset the values for CM/Secret refs.
    helm upgrade -i castai-spot-handler castai-helm/castai-spot-handler -n castai-agent $HELM_SERVERSIDE_APPLY \
      --set castai.apiKey=$CASTAI_API_TOKEN \
      --set castai.apiURL="$CASTAI_API_URL" \
      --set castai.clusterID="$CASTAI_CLUSTER_ID" \
      --set castai.provider=aws \
      --set castai.clusterIdConfigMapKeyRef.name=null \
      --set castai.clusterIdSecretKeyRef.name=null \
      --set phase2Permissions="$INSTALL_AUTOSCALER"
  fi

  echo "Finished installing castai-spot-handler"
}

function enable_umbrella_components() {
  echo "Upgrading castai umbrella chart to full mode."

  UMBRELLA_ARGS=(
    --reset-then-reuse-values
    --set tags.readonly=false
    --set tags.full=true
    --set global.castai.apiKey="$CASTAI_API_TOKEN"
    # Re-enable spot-handler: Phase 1 sets autoscaler.castai-spot-handler.enabled=false,
    # and --reset-then-reuse-values carries it over. The condition field in Chart.yaml
    # takes precedence over tags, so we must explicitly re-enable it here.
    --set autoscaler.castai-spot-handler.enabled=true
  )

  UMBRELLA_ARGS+=(--set autoscaler.castai-cluster-controller.autoscaling.enabled="$(is_true "$INSTALL_AUTOSCALER" && echo true || echo false)")

  if is_true "$INSTALL_WORKLOAD_AUTOSCALER"; then
    UMBRELLA_ARGS+=(--set autoscaler.castai-evictor.replicaCount=1)
  else
    UMBRELLA_ARGS+=(--set autoscaler.castai-evictor.replicaCount=0)
  fi

  if is_true "$INSTALL_SECURITY_AGENT" || is_true "$INSTALL_NETFLOW_EXPORTER" || is_true "$INSTALL_GPU_METRICS_EXPORTER"; then
    UMBRELLA_ARGS+=(--set autoscaler.castai-kvisor.enabled=true)
    UMBRELLA_ARGS+=(--set "autoscaler.castai-kvisor.castai.grpcAddr=$CASTAI_KVISOR_GRPC_URL")
    UMBRELLA_ARGS+=(--set "autoscaler.castai-kvisor.controller.enabled=true")
    UMBRELLA_ARGS+=(--set "autoscaler.castai-kvisor.controller.extraArgs.cloud-provider=eks")
    UMBRELLA_ARGS+=(--set "autoscaler.castai-kvisor.agent.enabled=true")
    UMBRELLA_ARGS+=(--set "autoscaler.castai-kvisor.agent.extraArgs.stats-enabled=true")
    UMBRELLA_ARGS+=(--set "autoscaler.castai-kvisor.agent.extraArgs.storage-stats-enabled=true")
    if is_true "$INSTALL_SECURITY_AGENT" && is_true "$INSTALL_SECURITY_IMAGE_SCANNING"; then
      UMBRELLA_ARGS+=(
        --set autoscaler.castai-kvisor.controller.extraArgs.image-scan-enabled=true
      )
    fi
    if is_true "$INSTALL_SECURITY_AGENT" && is_true "$INSTALL_SECURITY_COMPLIANCE"; then
      UMBRELLA_ARGS+=(
        --set autoscaler.castai-kvisor.controller.extraArgs.kube-bench-enabled=true
        --set autoscaler.castai-kvisor.controller.extraArgs.kube-linter-enabled=true
      )
    fi
    if is_true "$INSTALL_NETFLOW_EXPORTER"; then
      UMBRELLA_ARGS+=(--set autoscaler.castai-kvisor.agent.extraArgs.netflow-enabled=true)
      if helm status castai-egressd -n castai-agent >/dev/null 2>&1; then
        echo "Uninstalling castai-egressd (replaced by castai-kvisor netflow collection)."
        helm uninstall castai-egressd -n castai-agent
        echo "Finished uninstalling castai-egressd."
      fi
    fi
    if is_true "$INSTALL_GPU_METRICS_EXPORTER"; then
      UMBRELLA_ARGS+=(--set "autoscaler.castai-kvisor.agent.gpu.enabled=true")
      if helm status castai-gpu-metrics-exporter -n castai-agent >/dev/null 2>&1; then
        echo "Uninstalling castai-gpu-metrics-exporter (replaced by castai-kvisor GPU metrics collection)."
        helm uninstall castai-gpu-metrics-exporter -n castai-agent
        echo "Finished uninstalling castai-gpu-metrics-exporter."
      fi
    fi
  else
    UMBRELLA_ARGS+=(--set autoscaler.castai-kvisor.enabled=false)
  fi

  UMBRELLA_ARGS+=(--set autoscaler.castai-live.castai-aws-vpc-cni.enabled=true)

  if is_true "$INSTALL_WORKLOAD_AUTOSCALER"; then
    UMBRELLA_ARGS+=(--set autoscaler.castai-workload-autoscaler.enabled=true)
    UMBRELLA_ARGS+=(--set autoscaler.castai-workload-autoscaler-exporter.enabled=true)
  else
    UMBRELLA_ARGS+=(--set autoscaler.castai-workload-autoscaler.enabled=false)
    UMBRELLA_ARGS+=(--set autoscaler.castai-workload-autoscaler-exporter.enabled=false)
  fi

  if is_true "$INSTALL_POD_MUTATOR"; then
    UMBRELLA_ARGS+=(--set autoscaler.castai-pod-mutator.enabled=true)
  else
    UMBRELLA_ARGS+=(--set autoscaler.castai-pod-mutator.enabled=false)
  fi

  helm upgrade -i castai castai-helm/castai -n castai-agent $HELM_SERVERSIDE_APPLY \
    "${UMBRELLA_ARGS[@]}"

  echo "Finished upgrading castai umbrella chart."

  # Post-install: wait for cluster-controller rollout to ensure it is responding
  # before the reconciliation loop checks its status.
  echo "Waiting for castai-cluster-controller rollout..."
  kubectl rollout status deployment/castai-cluster-controller -n castai-agent --timeout=300s
  echo "castai-cluster-controller is ready."

  if is_true "$INSTALL_WORKLOAD_AUTOSCALER"; then
    echo "Waiting for castai-workload-autoscaler rollout..."
    kubectl rollout status deployment/castai-workload-autoscaler -n castai-agent --timeout=300s
    echo "castai-workload-autoscaler is ready."
  fi
}

function enable_autoscaler_agent() {
  echo "Installing autoscaler"

  echo "Installing autoscaler cloud components"
  echo "Fetching cluster information"
  CLUSTER=$(aws eks describe-cluster --name "$CLUSTER_NAME" --region "$REGION" --output json)
  CLUSTER_VPC=$(echo "$CLUSTER" | jq --raw-output '.cluster.resourcesVpcConfig.vpcId')

  CURRENT_CONTEXT=$(kubectl config view --minify -o jsonpath='{.clusters[].name}')
  echo "Checking current kubectl context"
  if ! [[ "$CURRENT_CONTEXT" == *"$CLUSTER_NAME"* ]]; then
  	echo "Error: the current kubectl context doesn't match the cluster. (kubectl config use-context my-cluster-name to select the correct context)"
  	exit 1
  fi

  # Get the current authentication mode
  current_auth_mode=$(aws eks describe-cluster --name $CLUSTER_NAME --region $REGION | grep authenticationMode | awk '{print $2}')
  echo "Authentication mode is $current_auth_mode"

  # Validating access to a cluster only if relevant authentication mode is used.
  if [[ "$current_auth_mode" == '"CONFIG_MAP"' || $current_auth_mode == "" ]]; then
    echo "Validating cluster access"
    if ! kubectl describe cm/aws-auth --namespace=kube-system >>/dev/null 2>&1; then
      echo "Error:'aws-auth' ConfigMap is missing; it is required to be present and accessible for this authentication mode"
      exit 1
    fi
  fi

  echo "Sending request to create cast.ai user ARN "
  RESPONSE=$(curl -sSL --write-out "HTTP_STATUS:%{http_code}" -X GET -H "X-API-Key: $CASTAI_API_TOKEN" "$CASTAI_API_URL/v1/kubernetes/external-clusters/$CASTAI_CLUSTER_ID/assume-role-user")
  RESPONSE_STATUS=$(echo "$RESPONSE" | tr -d '\n' | sed -e 's/.*HTTP_STATUS://')
  RESPONSE_BODY=$(echo "$RESPONSE" | sed -e 's/HTTP_STATUS\:.*//g')
  if [[ $RESPONSE_STATUS != "200" ]]; then
    echo "Failed to create cast.ai user ARN. HTTP status: $RESPONSE_STATUS"
    echo $RESPONSE_BODY
    exit 1
  fi

  USER_ARN=$(echo "$RESPONSE_BODY" | jq -r '.arn')
  echo "USER_ARN: $USER_ARN"
  if [[ "$USER_ARN" == "" || "$USER_ARN" == "null" ]]; then
    echo "Failed to create cast.ai user ARN"
    echo $RESPONSE_BODY
    exit 1
  fi

  # Customer-managed IAM mode.
  # The security team creates and owns every IAM object. This script only
  # validates those objects and never invokes an IAM mutation.
  : "${CASTAI_ROLE_NAME:?CASTAI_ROLE_NAME is required}"
  : "${CASTAI_POLICY_ARN:?CASTAI_POLICY_ARN is required}"
  : "${CASTAI_NODE_ROLE_NAME:?CASTAI_NODE_ROLE_NAME is required}"
  : "${CASTAI_INSTANCE_PROFILE_NAME:?CASTAI_INSTANCE_PROFILE_NAME is required}"
  : "${EXPECTED_AWS_ACCOUNT_ID:?EXPECTED_AWS_ACCOUNT_ID is required}"

  EXPECTED_NODE_ROLE_NAME="cast-${CLUSTER_NAME:0:40}-eks-${CASTAI_CLUSTER_ID:0:8}"
  if [[ "$CASTAI_NODE_ROLE_NAME" != "$EXPECTED_NODE_ROLE_NAME" ||
    "$CASTAI_INSTANCE_PROFILE_NAME" != "$EXPECTED_NODE_ROLE_NAME" ]]; then
    echo "Error: node role and instance profile must both be named $EXPECTED_NODE_ROLE_NAME"
    echo "CAST resolves its default instance profile using this exact name."
    exit 1
  fi

  if is_true "${INSTALL_AI_OPTIMIZER_PROXY:-false}" ||
    is_true "${INSTALL_AI_OPTIMIZER_STORAGE:-false}"; then
    echo "Error: AI Optimizer storage onboarding contains separate IAM mutations and is not supported by this IAM-safe script"
    exit 1
  fi
  if is_true "${INSTALL_OMNI:-false}"; then
    echo "Error: OMNI executes an additional remote onboarding script and is not supported by this pinned workflow"
    exit 1
  fi

  ACCOUNT_NUMBER=$(aws sts get-caller-identity --output text --query 'Account')
  if [[ "$ACCOUNT_NUMBER" != "$EXPECTED_AWS_ACCOUNT_ID" ]]; then
    echo "Error: AWS account mismatch. Expected $EXPECTED_AWS_ACCOUNT_ID, got $ACCOUNT_NUMBER"
    exit 1
  fi

  ROLE_NAME="$CASTAI_ROLE_NAME"
  ROLE_JSON=$(aws iam get-role --role-name "$ROLE_NAME" --output json) || {
    echo "Error: customer-managed CAST role does not exist: $ROLE_NAME"
    exit 1
  }
  ROLE_ARN=$(echo "$ROLE_JSON" | jq -r '.Role.Arn')
  ROLE_TRUST=$(echo "$ROLE_JSON" | jq '.Role.AssumeRolePolicyDocument')
  if ! echo "$ROLE_TRUST" | jq -e --arg principal "$USER_ARN" --arg external "$CASTAI_CLUSTER_ID" '
    [.Statement[] |
      select(.Effect == "Allow") |
      select(
        (.Principal.AWS == $principal) or
        ((.Principal.AWS | type) == "array" and (.Principal.AWS | index($principal) != null))
      ) |
      select(
        .Action == "sts:AssumeRole" or
        ((.Action | type) == "array" and (.Action | index("sts:AssumeRole") != null))
      ) |
      select(.Condition.StringEquals["sts:ExternalId"] == $external)
    ] | length > 0
  ' >/dev/null; then
    echo "Error: $ROLE_NAME trust must allow $USER_ARN with ExternalId $CASTAI_CLUSTER_ID"
    exit 1
  fi

  aws iam get-policy --policy-arn "$CASTAI_POLICY_ARN" >/dev/null || {
    echo "Error: customer-managed CAST policy does not exist: $CASTAI_POLICY_ARN"
    exit 1
  }
  ATTACHED_CAST_POLICIES=$(aws iam list-attached-role-policies --role-name "$ROLE_NAME" --output json)
  required_cast_policies=(
    "$CASTAI_POLICY_ARN"
    arn:aws:iam::aws:policy/AmazonEC2ReadOnlyAccess
    arn:aws:iam::aws:policy/IAMReadOnlyAccess
  )
  for required_policy in "${required_cast_policies[@]}"; do
    if ! echo "$ATTACHED_CAST_POLICIES" | jq -e --arg arn "$required_policy" '
      .AttachedPolicies | any(.PolicyArn == $arn)
    ' >/dev/null; then
      echo "Error: required CAST role policy is missing from $ROLE_NAME: $required_policy"
      exit 1
    fi
  done
  aws iam get-role-policy --role-name "$ROLE_NAME" --policy-name "castai-user-policy-${CLUSTER_NAME}" >/dev/null || {
    echo "Error: required inline policy is missing: castai-user-policy-${CLUSTER_NAME}"
    exit 1
  }

  NODE_ROLE_JSON=$(aws iam get-role --role-name "$CASTAI_NODE_ROLE_NAME" --output json) || {
    echo "Error: customer-managed node role does not exist: $CASTAI_NODE_ROLE_NAME"
    exit 1
  }
  INSTANCE_ROLE_ARN=$(echo "$NODE_ROLE_JSON" | jq -r '.Role.Arn')
  if ! echo "$NODE_ROLE_JSON" | jq -e '
    [.Role.AssumeRolePolicyDocument.Statement[] |
      select(.Effect == "Allow") |
      select(
        (.Principal.Service == "ec2.amazonaws.com") or
        ((.Principal.Service | type) == "array" and (.Principal.Service | index("ec2.amazonaws.com") != null))
      ) |
      select(
        .Action == "sts:AssumeRole" or
        ((.Action | type) == "array" and (.Action | index("sts:AssumeRole") != null))
      )
    ] | length > 0
  ' >/dev/null; then
    echo "Error: $CASTAI_NODE_ROLE_NAME does not trust ec2.amazonaws.com"
    exit 1
  fi

  PROFILE_JSON=$(aws iam get-instance-profile --instance-profile-name "$CASTAI_INSTANCE_PROFILE_NAME" --output json) || {
    echo "Error: customer-managed instance profile does not exist: $CASTAI_INSTANCE_PROFILE_NAME"
    exit 1
  }
  if ! echo "$PROFILE_JSON" | jq -e --arg arn "$INSTANCE_ROLE_ARN" '
    .InstanceProfile.Roles | any(.Arn == $arn)
  ' >/dev/null; then
    echo "Error: instance profile $CASTAI_INSTANCE_PROFILE_NAME does not contain $CASTAI_NODE_ROLE_NAME"
    exit 1
  fi

  required_node_policies=(
    arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy
    arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly
    arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy
  )
  ATTACHED_NODE_POLICIES=$(aws iam list-attached-role-policies --role-name "$CASTAI_NODE_ROLE_NAME" --output json)
  for required_policy in "${required_node_policies[@]}"; do
    if ! echo "$ATTACHED_NODE_POLICIES" | jq -e --arg arn "$required_policy" '
      .AttachedPolicies | any(.PolicyArn == $arn)
    ' >/dev/null; then
      echo "Error: required node policy is missing from $CASTAI_NODE_ROLE_NAME: $required_policy"
      exit 1
    fi
  done

  if [[ $current_auth_mode == *API* ]]; then
    aws eks describe-access-entry --cluster-name "$CLUSTER_NAME" --principal-arn "$INSTANCE_ROLE_ARN" --region "$REGION" >/dev/null || {
      echo "Error: EKS access entry is missing for $INSTANCE_ROLE_ARN"
      exit 1
    }
  elif [[ "$current_auth_mode" == '"CONFIG_MAP"' || $current_auth_mode == "" ]]; then
    MAP_ROLES=$(kubectl get -n kube-system cm/aws-auth -o json | jq -r '.data.mapRoles // ""')
    if ! echo "$MAP_ROLES" | grep -Fq "$INSTANCE_ROLE_ARN"; then
      echo "Error: aws-auth does not contain $INSTANCE_ROLE_ARN"
      exit 1
    fi
  fi

  echo "Customer-managed IAM validation passed."
  echo "CAST role: $ROLE_ARN"
  echo "Node role: $INSTANCE_ROLE_ARN"
  echo "Instance profile: $CASTAI_INSTANCE_PROFILE_NAME"
  echo "IAM mutation is disabled in this script."

  create_security_group

  echo "Installing autoscaler cluster components"

  if is_true "$INSTALL_POD_PINNER" && ! is_true "$INSTALL_UMBRELLA"; then
    echo "Installing castai-pod-pinner."
    helm upgrade -i castai-pod-pinner castai-helm/castai-pod-pinner -n castai-agent \
      --set castai.apiURL=$CASTAI_API_URL \
      --set castai.grpcURL=$CASTAI_GRPC_URL \
      --set castai.apiKey=$CASTAI_API_TOKEN \
      --set castai.clusterID=$CASTAI_CLUSTER_ID \
      --set replicaCount=0
    echo "Finished installing castai-pod-pinner."
  fi

  if [[ $INSTALL_NVIDIA_DEVICE_PLUGIN = "true" ]]; then
    echo "Installing NVIDIA device plugin required for GPU support."

    # Pass values via stdin to avoid verbose --set flags and temporary files
    cat <<'EOF' | helm upgrade -i nvdp nvdp/nvidia-device-plugin -n castai-agent -f -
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
        # Discrete GPU nodes (PCI vendor ID 10de = NVIDIA)
        - matchExpressions:
            - key: feature.node.kubernetes.io/pci-10de.present
              operator: In
              values:
                - "true"
            - key: nvidia.com/gpu.dra
              operator: NotIn
              values:
                - "true"
        # Tegra-based systems (CPU vendor NVIDIA)
        - matchExpressions:
            - key: feature.node.kubernetes.io/cpu-model.vendor_id
              operator: In
              values:
                - "NVIDIA"
            - key: nvidia.com/gpu.dra
              operator: NotIn
              values:
                - "true"
        # Manually labeled GPU nodes
        - matchExpressions:
            - key: nvidia.com/gpu.present
              operator: In
              values:
                - "true"
            - key: nvidia.com/gpu.dra
              operator: NotIn
              values:
                - "true"
EOF

    echo "Finished installing NVIDIA device plugin."
  fi


  echo "Role ARN: ${ROLE_ARN}"
  API_URL="${CASTAI_API_URL}/v1/kubernetes/external-clusters/${CASTAI_CLUSTER_ID}"
  BODY='{"eks": { "assumeRoleArn": "'"$ROLE_ARN"'" }}'

  echo "Sending role ARN to CAST AI console..."
  RESPONSE=$(curl -sSL --write-out "HTTP_STATUS:%{http_code}" -X POST -H "X-API-Key: ${CASTAI_API_TOKEN}" -d "${BODY}" $API_URL)
  RESPONSE_STATUS=$(echo "$RESPONSE" | tr -d '\n' | sed -e 's/.*HTTP_STATUS://')
  RESPONSE_BODY=$(echo "$RESPONSE" | sed -e 's/HTTP_STATUS\:.*//g')

  if [[ $RESPONSE_STATUS -eq 200 ]]; then
    echo "Successfully sent."
  else
    echo "Couldn't save role ARN to CAST AI console. Try updating cluster role ARN manually."
    echo "Error details: status=$RESPONSE_STATUS content=$RESPONSE_BODY"
    exit 1
  fi
}

function setup_ai_optimizer_storage() {
  echo "Setting up AI Optimizer Data Storage"

  AI_OPTIMIZER_BUCKET_NAME="${AI_OPTIMIZER_BUCKET_NAME:-castai-ai-optimizer-proxy-storage-${CASTAI_CLUSTER_ID:0:8}}"

  if aws s3api head-bucket --bucket "$AI_OPTIMIZER_BUCKET_NAME" 2>/dev/null; then
    echo "S3 bucket already exists: '$AI_OPTIMIZER_BUCKET_NAME'"
  else
    echo "Creating S3 bucket: '$AI_OPTIMIZER_BUCKET_NAME'"

    aws s3api create-bucket \
        --bucket "$AI_OPTIMIZER_BUCKET_NAME" \
        --region "$REGION" \
        --create-bucket-configuration LocationConstraint="$REGION"

    aws s3api put-bucket-versioning \
      --bucket "$AI_OPTIMIZER_BUCKET_NAME" \
      --versioning-configuration Status=Enabled \
      --region "$REGION"

    aws s3api put-bucket-encryption \
      --bucket "$AI_OPTIMIZER_BUCKET_NAME" \
      --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}' \
      --region "$REGION"

    aws s3api put-public-access-block \
      --bucket "$AI_OPTIMIZER_BUCKET_NAME" \
      --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" \
      --region "$REGION"

    aws s3api put-bucket-tagging \
      --bucket "$AI_OPTIMIZER_BUCKET_NAME" \
      --tagging "TagSet=[{Key=cast:cluster-id,Value=${CASTAI_CLUSTER_ID}},{Key=cast:purpose,Value=castai-ai-optimizer-proxy-storage},{Key=Name,Value=AI Optimizer Data Storage}]" \
      --region "$REGION"

    echo "S3 bucket created successfully"
  fi

  echo "Setting up S3 access policy for AI Optimizer"

  S3_POLICY_NAME="CastAIOptimizerStoragePolicy-${CASTAI_CLUSTER_ID:0:8}"
  S3_POLICY_ARN="arn:${ARN_PARTITION}:iam::${ACCOUNT_NUMBER}:policy/${S3_POLICY_NAME}"
  S3_POLICY_DOCUMENT=$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "s3:ListBucket",
        "s3:GetBucketLocation",
        "s3:ListBucketVersions"
      ],
      "Resource": "arn:${ARN_PARTITION}:s3:::${AI_OPTIMIZER_BUCKET_NAME}"
    },
    {
      "Effect": "Allow",
      "Action": [
        "s3:GetObject",
        "s3:GetObjectVersion",
        "s3:PutObject",
        "s3:DeleteObject"
      ],
      "Resource": "arn:${ARN_PARTITION}:s3:::${AI_OPTIMIZER_BUCKET_NAME}/*"
    }
  ]
}
EOF
)

  if aws iam get-policy --policy-arn "$S3_POLICY_ARN" >>/dev/null 2>&1; then
    echo "S3 access policy already exists: '$S3_POLICY_NAME'"

    LAST_VERSION_ID=$(aws iam list-policy-versions --policy-arn "$S3_POLICY_ARN" --output text --query 'Versions[0].VersionId')
    CURRENT_POLICY_CONTENT=$(aws iam get-policy-version --policy-arn "$S3_POLICY_ARN" --version-id "$LAST_VERSION_ID" --query "PolicyVersion.Document" --output json)

    if ! json_equal "$CURRENT_POLICY_CONTENT" "$S3_POLICY_DOCUMENT"; then
      echo "Updating S3 access policy"
      VERSIONS=$(aws iam list-policy-versions --policy-arn "$S3_POLICY_ARN" --output text --query 'length(Versions[*])')
      if [ "$VERSIONS" -gt "4" ]; then
        OLDEST_VERSION_ID=$(aws iam list-policy-versions --policy-arn "$S3_POLICY_ARN" --output text --query 'Versions[-1].VersionId')
        echo "Deleting old policy version $OLDEST_VERSION_ID"
        aws iam delete-policy-version --policy-arn "$S3_POLICY_ARN" --version-id "$OLDEST_VERSION_ID"
      fi
      aws iam create-policy-version --policy-arn "$S3_POLICY_ARN" --policy-document "$S3_POLICY_DOCUMENT" --set-as-default
      echo "S3 access policy updated successfully"
    else
      echo "S3 access policy is up to date"
    fi
  else
    echo "Creating S3 access policy: '$S3_POLICY_NAME'"
    aws iam create-policy \
      --policy-name "$S3_POLICY_NAME" \
      --policy-document "$S3_POLICY_DOCUMENT" \
      --description "Policy for AI Optimizer to access S3 storage bucket"
    echo "S3 access policy created successfully"
  fi

  echo "Setting up IAM user for S3 access"

  AI_OPTIMIZER_USER_NAME="CastAIOptimizerUser-${CASTAI_CLUSTER_ID:0:8}"

  if aws iam get-user --user-name "$AI_OPTIMIZER_USER_NAME" >>/dev/null 2>&1; then
    echo "IAM user already exists: '$AI_OPTIMIZER_USER_NAME'"
  else
    echo "Creating IAM user: '$AI_OPTIMIZER_USER_NAME'"
    aws iam create-user \
      --user-name "$AI_OPTIMIZER_USER_NAME" \
      --tags "Key=cast:cluster-id,Value=${CASTAI_CLUSTER_ID}" "Key=cast:purpose,Value=castai-ai-optimizer-proxy-storage"
    echo "IAM user created successfully"
  fi

  echo "Attaching S3 access policy to IAM user"
  aws iam attach-user-policy \
    --user-name "$AI_OPTIMIZER_USER_NAME" \
    --policy-arn "$S3_POLICY_ARN"
  echo "S3 policy attached successfully"

  echo "Setting up access credentials"

  AI_OPTIMIZER_CREDENTIALS_SECRET="castai-ai-optimizer-proxy-s3-credentials"

  if kubectl get secret "$AI_OPTIMIZER_CREDENTIALS_SECRET" --namespace castai-agent >>/dev/null 2>&1; then
    echo "Kubernetes secret already exists: '$AI_OPTIMIZER_CREDENTIALS_SECRET'"
    echo "Using existing credentials from secret"
  else
    echo "Creating access credentials for IAM user"
    CREDENTIALS=$(aws iam create-access-key --user-name "$AI_OPTIMIZER_USER_NAME" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text)
    ACCESS_KEY_ID=$(echo "$CREDENTIALS" | awk '{print $1}')
    SECRET_ACCESS_KEY=$(echo "$CREDENTIALS" | awk '{print $2}')
    echo "Access key created: $ACCESS_KEY_ID"

    echo "Creating Kubernetes secret with credentials"
    kubectl create secret generic "$AI_OPTIMIZER_CREDENTIALS_SECRET" \
      --namespace castai-agent \
      --from-literal=AWS_ACCESS_KEY_ID="$ACCESS_KEY_ID" \
      --from-literal=AWS_SECRET_ACCESS_KEY="$SECRET_ACCESS_KEY"
    echo "Kubernetes secret created successfully"
  fi

  export AI_OPTIMIZER_BUCKET_NAME
  export AI_OPTIMIZER_CREDENTIALS_SECRET
  echo "Finished setting up AI Optimizer Storage"
}

function enable_ai_optimizer_proxy() {
  echo "Installing AI Optimizer Proxy"

  HELM_ARGS=(
    --set castai.apiKey="$CASTAI_API_TOKEN"
    --set castai.clusterID="$CASTAI_CLUSTER_ID"
    --set castai.apiURL="$CASTAI_API_URL"
    --set createNamespace=true
  )

  if is_true "$INSTALL_AI_OPTIMIZER_STORAGE"; then
    echo "Configuring AI Optimizer Proxy with S3 storage access"
    HELM_ARGS+=(
      --set storage.enabled=true
      --set storage.type="s3"
      --set storage.s3.bucketName="$AI_OPTIMIZER_BUCKET_NAME"
      --set storage.s3.region="$REGION"
      --set storage.s3.credentialsSecretName="$AI_OPTIMIZER_CREDENTIALS_SECRET"
    )
  fi

  echo "Installing castai-ai-optimizer-proxy."
  helm upgrade -i castai-ai-optimizer-proxy castai-helm/castai-ai-optimizer-proxy -n castai-agent "${HELM_ARGS[@]}"
  echo "Finished installing castai-ai-optimizer-proxy."
}

# Run pre-flight checks before anything to avoid failing midways.
if [[ ${PREFLIGHT_CHECKS:-true} = "true" ]]; then
  PERMS=()
  if [[ $INSTALL_AUTOSCALER = "true" ]]; then
    PERMS+=(
      # STS
      "sts:GetCallerIdentity"
      # EKS
      "eks:DescribeCluster"
      "eks:ListNodegroups"
      "eks:DescribeNodegroup"
      "eks:ListAccessEntries"
      "eks:CreateAccessEntry"
      # IAM - Roles
      "iam:GetRole"
      "iam:CreateRole"
      "iam:UpdateAssumeRolePolicy"
      # IAM - Instance Profiles
      "iam:GetInstanceProfile"
      "iam:CreateInstanceProfile"
      "iam:AddRoleToInstanceProfile"
      # IAM - Policies
      "iam:ListPolicies"
      "iam:GetPolicy"
      "iam:CreatePolicy"
      "iam:ListPolicyVersions"
      "iam:GetPolicyVersion"
      "iam:CreatePolicyVersion"
      "iam:DeletePolicyVersion"
      "iam:AttachRolePolicy"
      "iam:PutRolePolicy"
      "iam:ListAttachedRolePolicies"
      "iam:CreateServiceLinkedRole"
      "iam:PassRole"
      # EC2 - Security Groups
      "ec2:DescribeSecurityGroups"
      "ec2:CreateSecurityGroup"
      "ec2:AuthorizeSecurityGroupEgress"
      "ec2:AuthorizeSecurityGroupIngress"
      "ec2:CreateTags"
      # EC2 - Launch Templates (copy_extended_policies)
      "ec2:DescribeLaunchTemplateVersions"
      # Autoscaling (copy_extended_policies)
      "autoscaling:DescribeAutoScalingGroups"
    )
  fi

  if [[ $INSTALL_AI_OPTIMIZER_PROXY = "true" && $INSTALL_AI_OPTIMIZER_STORAGE = "true" ]]; then
    PERMS+=(
      # S3
      "s3:ListBucket"
      "s3:CreateBucket"
      "s3:PutBucketVersioning"
      "s3:PutEncryptionConfiguration"
      "s3:PutBucketPublicAccessBlock"
      "s3:PutBucketTagging"
      # IAM - User management
      "iam:GetUser"
      "iam:CreateUser"
      "iam:TagUser"
      "iam:AttachUserPolicy"
      "iam:CreateAccessKey"
      # IAM - Policy management
      "iam:GetPolicy"
      "iam:CreatePolicy"
      "iam:ListPolicyVersions"
      "iam:GetPolicyVersion"
      "iam:CreatePolicyVersion"
      "iam:DeletePolicyVersion"
    )
  fi

  validate_aws_permissions "${PERMS[@]}"
fi

HELM_VERSION_OUTPUT="$(helm version --template "{{.Version}}")"
HELM_VERSION="${HELM_VERSION_OUTPUT#[vV]}"
HELM_VERSION_MAJOR="${HELM_VERSION%%.*}"
HELM_ALL_STATES="--all"
if [ "$HELM_VERSION_MAJOR" -ge 4 ] 2>/dev/null; then
  # Helm 4 lists all release states by default, --all flag no longer exists
  HELM_ALL_STATES=""
fi

echo "Adding helm repositories for CAST AI required charts."
helm repo add castai-helm https://castai.github.io/helm-charts
if [[ $INSTALL_AUTOSCALER = "true" && $INSTALL_NVIDIA_DEVICE_PLUGIN = "true" ]]; then
	helm repo add nvdp https://nvidia.github.io/k8s-device-plugin
	helm repo update nvdp
fi
helm repo update castai-helm
echo "Finished adding helm charts repositories."

# If umbrella mode is requested but a standalone castai-agent release already exists,
# fall back to individual charts onboarding to avoid conflicts with the umbrella's
# embedded castai-agent sub-chart.
if is_true "$INSTALL_UMBRELLA"; then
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
if is_true "$INSTALL_UMBRELLA"; then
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
if ! is_true "$INSTALL_UMBRELLA"; then
  if ! umbrella_releases=$(helm list $HELM_ALL_STATES -n castai-agent -f "^castai$" -o json); then
    echo "Error: failed to check for existing umbrella release."
    exit 1
  fi
  if [ "$(echo "$umbrella_releases" | jq 'length')" -gt 0 ]; then
    echo "Umbrella release detected. Keeping umbrella onboarding flow."
    INSTALL_UMBRELLA="true"
  fi
fi

if is_true "$INSTALL_UMBRELLA"; then
  if is_true "$INSTALL_OPERATOR" || is_true "$OPERATOR_MANAGED"; then
    echo "Error: INSTALL_OPERATOR and OPERATOR_MANAGED are not compatible with INSTALL_UMBRELLA."
    exit 1
  fi
  if is_true "$INSTALL_KENT"; then
    echo "Error: INSTALL_KENT is not compatible with INSTALL_UMBRELLA."
    exit 1
  fi

  # Deploy umbrella components first so that cluster-controller is running
  # before credentials are sent (which triggers reconciliation in external-provisioner).
  # This mirrors the non-umbrella flow where enable_base_components installs
  # cluster-controller before enable_autoscaler_agent sends credentials.
  enable_umbrella_components

  if [[ $INSTALL_AUTOSCALER = "true" ]]; then
    enable_autoscaler_agent
  fi
else
  enable_base_components

  if [[ $INSTALL_AUTOSCALER = "true" ]]; then
    enable_autoscaler_agent
  fi

  if [[ $INSTALL_AUTOSCALER = "true" || $INSTALL_WORKLOAD_AUTOSCALER = "true" || ($INSTALL_KENT = "true" && $INSTALL_EVICTOR = "true") ]]; then
    REPOSITORY="${REPOSITORY:-us-docker.pkg.dev/castai-hub/library}"
  SCALE_OPTS="--set replicaCount=-0"
  if [[ ($INSTALL_KENT = "true" && $INSTALL_EVICTOR = "true") || $INSTALL_WORKLOAD_AUTOSCALER = "true" ]]; then
    SCALE_OPTS=""
  fi
  echo "Installing castai-evictor."
  helm upgrade -i castai-evictor castai-helm/castai-evictor -n castai-agent $SCALE_OPTS \
    --set image.repository=$REPOSITORY/evictor
  echo "Finished installing castai-evictor."

  fi

  if [[ $INSTALL_SECURITY_AGENT = "true" || "$INSTALL_NETFLOW_EXPORTER" == "true" || "$INSTALL_GPU_METRICS_EXPORTER" == "true" ]]; then
    K8S_PROVIDER="eks"
    if [ -z $CASTAI_KVISOR_GRPC_URL ] || [ -z $CASTAI_API_URL ] || [ -z $CASTAI_CLUSTER_ID ]; then
    echo "CASTAI_KVISOR_GRPC_URL, CASTAI_API_URL or CASTAI_CLUSTER_ID variables were not provided"
    exit 1
  fi

  if [ -z $K8S_PROVIDER ]; then
    echo "K8S_PROVIDER is not provided"
    exit 1
  fi

  # Cast AI configuration
  value_overrides="--set castai.apiURL=$CASTAI_API_URL \
                    --set castai.grpcAddr=$CASTAI_KVISOR_GRPC_URL \
                    --set castai.apiKey=$CASTAI_API_TOKEN \
                    --set castai.clusterID=$CASTAI_CLUSTER_ID \
                    --set castai.clusterIdConfigMapKeyRef.name=null \
                    --set castai.clusterIdSecretKeyRef.name=null"

  # Kvisor controller default configuration
  value_overrides="$value_overrides \
    --set controller.enabled=true \
    --set controller.extraArgs.cloud-provider=$K8S_PROVIDER"

  # Kvisor agent default configuration
  value_overrides="$value_overrides \
    --set agent.enabled=true \
    --set agent.extraArgs.stats-enabled=true \
    --set agent.extraArgs.storage-stats-enabled=true"

  # Enable kvisor security features
  if [[ $INSTALL_SECURITY_AGENT = "true" ]] && [[ $INSTALL_SECURITY_IMAGE_SCANNING = "true" ]]; then
    value_overrides="$value_overrides \
      --set controller.extraArgs.image-scan-enabled=true"
  fi
  if [[ $INSTALL_SECURITY_AGENT = "true" ]] && [[ $INSTALL_SECURITY_COMPLIANCE = "true" ]]; then
    value_overrides="$value_overrides \
        --set controller.extraArgs.kube-bench-enabled=true \
        --set controller.extraArgs.kube-linter-enabled=true"
  fi

  # Enable netflow feature
  if [[ $INSTALL_NETFLOW_EXPORTER = "true" ]]; then
    value_overrides="$value_overrides \
      --set agent.extraArgs.netflow-enabled=true"

    if helm status castai-egressd -n castai-agent >/dev/null 2>&1; then
      echo "Uninstalling castai-egressd (Replaced by new castai-kvisor netflow collection)."
      helm uninstall castai-egressd -n castai-agent
      echo "Finished uninstalling castai-egressd."
    fi
  fi

  # Enable GPU support
  if [[ $INSTALL_GPU_METRICS_EXPORTER = "true" ]]; then
    value_overrides="$value_overrides \
      --set agent.gpu.enabled=true"

    if helm status castai-gpu-metrics-exporter -n castai-agent >/dev/null 2>&1; then
      echo "Uninstalling castai-gpu-metrics-exporter (replaced by castai-kvisor GPU metrics collection)."
      helm uninstall castai-gpu-metrics-exporter -n castai-agent
      echo "Finished uninstalling castai-gpu-metrics-exporter."
    fi
  fi

  echo "Installing castai-kvisor."

  helm upgrade -i castai-kvisor castai-helm/castai-kvisor -n castai-agent --reset-then-reuse-values \
    $value_overrides

  echo "Finished installing castai-kvisor."

  fi

  if [[ $INSTALL_WORKLOAD_AUTOSCALER = "true" ]]; then
    K8S_PROVIDER="eks"
    WORKLOAD_AUTOSCALER_CONFIG_SOURCE="castai-cluster-controller"
  WORKLOAD_AUTOSCALER_CHART=${WORKLOAD_AUTOSCALER_CHART:-"castai-helm/castai-workload-autoscaler"}
  WORKLOAD_AUTOSCALER_EXPORTER_CHART=${WORKLOAD_AUTOSCALER_EXPORTER_CHART:-"castai-helm/castai-workload-autoscaler-exporter"}
  WORKLOAD_AUTOSCALER_EXPORTER_TELEMETRY_URL=${WORKLOAD_AUTOSCALER_EXPORTER_TELEMETRY_URL:-"telemetry.prod-master.cast.ai:443"}

  bare_header() {
    HEADER_COLOR="6" # cyan
    if tput bold &>/dev/null && tput sgr0 &>/dev/null; then
      tput bold
      if tput setaf "$HEADER_COLOR" &>/dev/null; then
        tput setaf "$HEADER_COLOR"
      fi
      echo "█ $@"
      tput sgr0
    else
      echo "█ $@"
    fi
  }

  success() {
    HEADER_COLOR="2" # green
    if tput bold &>/dev/null && tput sgr0 &>/dev/null; then
      tput bold
      if tput setaf "$HEADER_COLOR" &>/dev/null; then
        tput setaf "$HEADER_COLOR"
      fi
      echo "✓ $@"
      tput sgr0
    else
      echo "✓ $@"
    fi
  }

  header() {
    echo
    bare_header $@
  }

  is_k8s_404() {
    case "$1" in
    *"the server could not find the requested resource"*) return 0 ;;
    *"not found"*) return 0 ;;
    *) return 1 ;;
    esac
  }

  install_metrics_server() {
    METRICS_SHOULD_INSTALL=0
    METRICS_CRD_LOGS=$(kubectl get --raw /apis/metrics.k8s.io 2>&1) && METRICS_CRD_RC=0 || METRICS_CRD_RC=$?
    if [ $METRICS_CRD_RC -ne 0 ]; then
      METRICS_DEPLOYMENT_LOGS=$(kubectl get deployment metrics-server -n kube-system 2>&1) && METRICS_DEPLOYMENT_RC=0 || METRICS_DEPLOYMENT_RC=$?
      if [ $METRICS_DEPLOYMENT_RC -ne 0 ]; then
        if is_k8s_404 "$METRICS_DEPLOYMENT_LOGS"; then
          METRICS_SHOULD_INSTALL=1
        else
          header "Installing Kubernetes metrics-server."
          echo "Could not determine metrics-server installation status, skipping."
          echo "$ kubectl get --raw /apis/metrics.k8s.io"
          echo "$METRICS_CRD_LOGS"
          echo "$ kubectl get deployment metrics-server -n kube-system"
          echo "$METRICS_DEPLOYMENT_LOGS"
        fi
      fi
    fi

    if [ $METRICS_SHOULD_INSTALL -eq 1 ]; then
      header "Installing Kubernetes metrics-server."
      kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
      success "Finished installing Kubernetes metrics-server."

      header "Waiting for Kubernetes metrics-server to be ready."
      INSECURE_TLS_HANDLED=0
      INTERNAL_NETWORKING_HANDLED=0
      while ! kubectl -nkube-system wait "--for=condition=Ready" pod -l k8s-app=metrics-server --timeout=5s >/dev/null 2>&1; do
        # Handle the case when --kubelet-insecure-tls is required, i.e. local machines or Linode
        if [[ "$INSECURE_TLS_HANDLED" == "0" && "$(kubectl -nkube-system logs -l k8s-app=metrics-server 2>&1 | grep 'cannot validate certificate')" != "" ]]; then
          header "Enabling self-signed certificate support in Kubernetes metrics-server."
          kubectl -nkube-system patch deployment metrics-server --type json -p='[{"op": "add", "path": "/spec/template/spec/containers/0/args/-", "value": "--kubelet-insecure-tls"}]' -n kube-system
          header "Waiting for Kubernetes metrics-server to be ready after changes."
          INSECURE_TLS_HANDLED=1
        elif [[ "$INTERNAL_NETWORKING_HANDLED" == "0" && "$(kubectl -nkube-system logs -l k8s-app=metrics-server 2>&1 | grep 'dial tcp')" != "" ]]; then
          header "Enabling InternalIP as an address preference in Kubernetes metrics-server."
          kubectl -nkube-system patch deployment metrics-server --type json -p='[{"op": "add", "path": "/spec/template/spec/containers/0/args/-", "value": "--kubelet-preferred-address-types=InternalIP,Hostname,InternalDNS,ExternalDNS,ExternalIP"}]' -n kube-system
          header "Waiting for Kubernetes metrics-server to be ready after changes."
          INTERNAL_NETWORKING_HANDLED=1
        fi

        sleep 5
      done
      success "Kubernetes metrics-server is ready."
    fi
  }

  install_workload_autoscaler() {
    header "Installing castai-workload-autoscaler."
    helm upgrade --reset-then-reuse-values -i castai-workload-autoscaler -n castai-agent $WORKLOAD_AUTOSCALER_EXTRA_HELM_OPTS \
      --set castai.apiKeySecretRef="$WORKLOAD_AUTOSCALER_CONFIG_SOURCE" \
      --set castai.configMapRef="$WORKLOAD_AUTOSCALER_CONFIG_SOURCE" \
      --set castai.telemetryURL="$WORKLOAD_AUTOSCALER_EXPORTER_TELEMETRY_URL" \
      "$WORKLOAD_AUTOSCALER_CHART"
    success "Finished installing castai-workload-autoscaler."
  }

  install_workload_autoscaler_metrics_exporter() {
    header "Installing castai-workload-autoscaler-exporter."
    # --reset-then-reuse-values prevents overwriting current datasource configuration
    helm upgrade --reset-then-reuse-values -i castai-workload-autoscaler-exporter -n castai-agent $EXTRA_CME_HELM_OPTS \
      --set castai.apiKeySecretRef="$WORKLOAD_AUTOSCALER_CONFIG_SOURCE" \
      --set castai.configMapRef="$WORKLOAD_AUTOSCALER_CONFIG_SOURCE" \
      --set castai.telemetryURL="$WORKLOAD_AUTOSCALER_EXPORTER_TELEMETRY_URL" \
      "$WORKLOAD_AUTOSCALER_EXPORTER_CHART"
    success "Finished installing castai-workload-autoscaler-exporter."
  }

  test_workload_autoscaler_logs() {
    echo -e "Test of castai-workload-autoscaler has failed. See: https://docs.cast.ai/docs/workload-autoscaling-overview#failed-helm-test-hooks\n"
    kubectl logs -n castai-agent pod/test-castai-workload-autoscaler-verification
    exit 1
  }

  test_workload_autoscaler() {
    header "Testing castai-workload-autoscaler."
    trap test_workload_autoscaler_logs INT TERM ERR
    kubectl rollout status deployment/castai-workload-autoscaler -n castai-agent --timeout=300s
    helm test castai-workload-autoscaler -n castai-agent
    success "Finished testing castai-workload-autoscaler."
  }

  main() {
    install_metrics_server
    install_workload_autoscaler_metrics_exporter
    install_workload_autoscaler
    test_workload_autoscaler
  }

  main

  fi

  if [[ $INSTALL_POD_MUTATOR = "true" ]]; then
    #!/bin/bash
  set -e

  # Check if required commands are installed
  if ! [ -x "$(command -v kubectl)" ]; then
    echo "Error: kubectl is not installed."
    exit 1
  fi

  if ! [ -x "$(command -v helm)" ]; then
    echo "Error: helm is not installed."
    exit 1
  fi

  if ! [ -x "$(command -v jq)" ]; then
    echo "Error: jq is not installed."
    exit 1
  fi

  CAST_NS=castai-agent
  CAST_AGENT_MIN_VERSION="castai-agent-0.111.0"

  echo "Starting installation of castai-pod-mutator."

  # Check if CASTAI_API_URL is set
  if [ -z "${CASTAI_API_URL}" ]; then
    echo "Please provide CASTAI_API_URL."
    exit 1
  fi

  CASTWARE_CASTAI_API_URL="${CASTWARE_CASTAI_API_URL:-$CASTAI_API_URL}"

  # Check if CASTAI_API_TOKEN is set
  if [ -z "${CASTAI_API_TOKEN}" ]; then
    echo "Please provide CASTAI_API_TOKEN. You can create it in the CAST AI Console."
    exit 1
  fi

  # Check if CASTAI_CLUSTER_ID is set
  if [ -z "${CASTAI_CLUSTER_ID}" ]; then
    echo "Please provide CASTAI_CLUSTER_ID. You can check it in the CAST AI Console."
    exit 1
  fi

  # Check if CAST AI namespace exists
  if ! kubectl get namespace $CAST_NS >>/dev/null 2>&1; then
    echo "CAST AI namespace not found. Please make sure your cluster is fully onboarded first."
    exit 1
  fi

  if ! helm status cluster-controller -n $CAST_NS >>/dev/null 2>&1; then
    echo "CAST AI cluster-controller not found. Please make sure latest version is installed https://docs.cast.ai/docs/cluster-controller"
    exit 1
  fi

  if ! kubectl get deployment castai-agent -n $CAST_NS >>/dev/null 2>&1; then
    echo "CAST AI agent not found. Please install the latest version using the CAST AI Console UI or Helm: https://docs.cast.ai/docs/helm-charts"
    exit 1
  fi

  INSTALLED=$(kubectl get deployment castai-agent -n $CAST_NS -o jsonpath='{.metadata.labels.helm\.sh/chart}' 2>/dev/null)
  if [ -z "$INSTALLED" ]; then
    echo "Error: Could not determine CAST AI agent version."
    exit 1
  fi

  INSTALLED_VERSION="${INSTALLED##*-}"
  REQUIRED_VERSION="${CAST_AGENT_MIN_VERSION##*-}"
  if [ "$(printf '%s\n%s\n' "$REQUIRED_VERSION" "$INSTALLED_VERSION" | sort -V | head -n1)" != "$REQUIRED_VERSION" ]; then
    echo "CAST AI agent version '${REQUIRED_VERSION}' or greater is required. Current version '${INSTALLED_VERSION}'. Please upgrade using the CAST AI Console UI or Helm: https://docs.cast.ai/docs/helm-charts"
    exit 1
  fi

  echo "Adding helm repository for CAST AI charts."
  helm repo add castai-helm https://castai.github.io/helm-charts
  helm repo update castai-helm

  echo "Installing castai-pod-mutator."
  helm upgrade -i pod-mutator --create-namespace -n $CAST_NS \
    --set castai.apiUrl=${CASTWARE_CASTAI_API_URL} \
    --set castai.apiKey=${CASTAI_API_TOKEN} \
    --set castai.clusterID=${CASTAI_CLUSTER_ID} \
    castai-helm/castai-pod-mutator

  fi

  if [[ $INSTALL_LIVE_MIGRATION = "true" ]]; then
    K8S_PROVIDER="eks"
    #!/bin/bash
  echo "Starting installation of castai-live."

  if [ -z "$(command -v helm)" ]; then
    echo "helm is not installed. Please install helm first."
    exit 1
  fi

  if [ -z "$(command -v kubectl)" ]; then
    echo "kubectl is not installed. Please install kubectl first."
    exit 1
  fi

  HELM_VERSION_OUTPUT="$(helm version --template "{{.Version}}")"
  HELM_VERSION="${HELM_VERSION_OUTPUT#[vV]}"
  HELM_VERSION_MAJOR="${HELM_VERSION%%.*}"
  HELM_VERSION_MINOR_PATCH="${HELM_VERSION#*.}"
  HELM_VERSION_MINOR="${HELM_VERSION_MINOR_PATCH%%.*}"

  # Check if CASTAI_API_URL is set
  if [ -z "${CASTAI_API_URL}" ]; then
    echo "Please provide CASTAI_API_URL."
    exit 1
  fi

  CASTWARE_CASTAI_API_URL="${CASTWARE_CASTAI_API_URL:-$CASTAI_API_URL}"

  # Check if CASTAI_API_TOKEN is set
  if [ -z "${CASTAI_API_TOKEN}" ]; then
    echo "Please provide CASTAI_API_TOKEN. You can create it in the CAST AI Console."
    exit 1
  fi

  # Check if CASTAI_CLUSTER_ID is set
  if [ -z "${CASTAI_CLUSTER_ID}" ]; then
    echo "Please provide CASTAI_CLUSTER_ID. You can check it in the CAST AI Console."
    exit 1
  fi

  # Check if K8S_PROVIDER is set
  if [ -z $K8S_PROVIDER ]; then
    echo "K8S_PROVIDER is not provided"
    exit 1
  fi

  if [ $K8S_PROVIDER == "eks" ]; then
    VPC_CNI_VALUES='--set castai-aws-vpc-cni.enabled=true'
  else
    VPC_CNI_VALUES='--set castai-aws-vpc-cni.enabled=false'
  fi

  LIVE_SERVERSIDE_APPLY=""
  if [ "$HELM_VERSION_MAJOR" -eq 4 ]; then
    LIVE_SERVERSIDE_APPLY="--server-side=false"
  fi

  echo "Installing castai-live."
  helm upgrade -i castai-live \
    $LIVE_SERVERSIDE_APPLY \
    --create-namespace -n "castai-agent" \
    --set "castai.apiUrl=${CASTWARE_CASTAI_API_URL}" \
    --set "castai.apiKey=${CASTAI_API_TOKEN}" \
    --set "castai.clusterID=${CASTAI_CLUSTER_ID}" \
    $VPC_CNI_VALUES \
    castai-helm/castai-live
  echo "Finished installing castai-live."

  fi

  if [[ $INSTALL_KENT = "true" ]]; then
    #!/bin/bash
  set -e

  CASTAI_API_URL="${CASTAI_API_URL:-https://api.cast.ai}"
  CONFIG_MAP_NAME="castai-agent-metadata"
  CLUSTER_ID_JSON_PATH='{.data.CLUSTER_ID}'

  bare_header() {
    HEADER_COLOR="6" # cyan
    if tput bold &>/dev/null && tput sgr0 &>/dev/null; then
      tput bold
      if tput setaf "$HEADER_COLOR" &>/dev/null; then
        tput setaf "$HEADER_COLOR"
      fi
      echo "█ $@"
      tput sgr0
    else
      echo "█ $@"
    fi
  }

  success() {
    HEADER_COLOR="2" # green
    if tput bold &>/dev/null && tput sgr0 &>/dev/null; then
      tput bold
      if tput setaf "$HEADER_COLOR" &>/dev/null; then
        tput setaf "$HEADER_COLOR"
      fi
      echo "✓ $@"
      tput sgr0
    else
      echo "✓ $@"
    fi
  }

  header() {
    echo
    bare_header $@
  }

  bare_header "Verifying dependencies."

  if [ -z $CASTAI_API_TOKEN ] || [ -z $CASTAI_API_URL ] || [ -z $CASTAI_CLUSTER_ID ]; then
    echo "CASTAI_API_TOKEN, CASTAI_API_URL or CASTAI_CLUSTER_ID variables were not provided"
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

  if ! [ -x "$(command -v jq)" ]; then
    echo "Error: jq is not installed"
    exit 1
  fi

  header "Adding cast-ai helm charts."
  helm repo add castai-helm https://castai.github.io/helm-charts
  helm repo update castai-helm
  success "Finished adding cast-ai helm charts."

  KENTROLLER_HELM_ARGS=""

  if [ "$ENABLE_SPOT_PREDICTION" = "true" ]; then
    KENTROLLER_HELM_ARGS="$KENTROLLER_HELM_ARGS --set castai.spotinterruptionprediction.enabled=true"
  fi

  if [ "$ENABLE_REBALANCING" = "true" ]; then
    KENTROLLER_HELM_ARGS="$KENTROLLER_HELM_ARGS --set castai.rebalancing.enabled=true"
  fi

  header "Installing castai-kentroller."
  helm upgrade -i castai-kentroller castai-helm/castai-kentroller -n "$CAST_NS" \
    --set castai.apiKey=$CASTAI_API_TOKEN \
    --set castai.clusterID=$CASTAI_CLUSTER_ID \
    --set castai.apiURL=$CASTAI_API_URL \
    $KENTROLLER_HELM_ARGS
  success "Finished installing castai-kentroller."

  fi
fi

if [[ $INSTALL_AI_OPTIMIZER_PROXY = "true" ]]; then
  if [[ $INSTALL_AI_OPTIMIZER_STORAGE = "true" ]]; then
    setup_ai_optimizer_storage
  fi
  enable_ai_optimizer_proxy
fi

if [[ $INSTALL_OMNI = "true" ]]; then
  RESPONSE=$(curl -sSL --write-out "HTTP_STATUS:%{http_code}" -X POST -H "X-API-Key: $CASTAI_API_TOKEN" "$CASTAI_API_URL/omni-provisioner/v1beta/organizations/$CASTAI_ORGANIZATION_ID/clusters/$CASTAI_CLUSTER_ID:onboard")
  RESPONSE_STATUS=$(echo "$RESPONSE" | tr -d '\n' | sed -e 's/.*HTTP_STATUS://')
  RESPONSE_BODY=$(echo "$RESPONSE" | sed -e 's/HTTP_STATUS\:.*//g')
  if [[ $RESPONSE_STATUS != "200" ]]; then
    echo "Failed to get Omni onboarding script. HTTP status: $RESPONSE_STATUS"
    echo $RESPONSE_BODY
    exit 1
  fi

  bash -c "$(echo $RESPONSE_BODY | jq -r '.script')"

fi

echo "Scaling castai-agent:"
kubectl scale deployments/castai-agent --replicas=2 --namespace castai-agent
