#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAGE1="$SCRIPT_DIR/connect-and-enable-castai-customer-managed-iam.sh"
EKS_SCRIPT="$SCRIPT_DIR/castai-eks-onboarding-customer-managed-iam.sh"

EXPECTED_STAGE1_SHA256="5b020e783ad0a6b6d30fd1b12d6c8085d8808ab02f8c8dd3fca3a00c0ba30d37"
EXPECTED_EKS_SHA256="9454d28208d587d35668b3b2466662aee01b5978aeb92c83409dadb3f9fec2c9"

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    echo "Error: shasum or sha256sum is required" >&2
    exit 1
  fi
}

[[ "$(sha256_file "$STAGE1")" == "$EXPECTED_STAGE1_SHA256" ]] || {
  echo "Error: stage-1 script checksum mismatch"
  exit 1
}
[[ "$(sha256_file "$EKS_SCRIPT")" == "$EXPECTED_EKS_SHA256" ]] || {
  echo "Error: EKS script checksum mismatch"
  exit 1
}

: "${CASTAI_API_TOKEN:?CASTAI_API_TOKEN is required}"
: "${CREDENTIALS_SCRIPT_API_TOKEN:?CREDENTIALS_SCRIPT_API_TOKEN is required}"
: "${EXPECTED_AWS_ACCOUNT_ID:?EXPECTED_AWS_ACCOUNT_ID is required}"
: "${EXPECTED_EKS_CLUSTER_NAME:?EXPECTED_EKS_CLUSTER_NAME is required}"
: "${EXPECTED_AWS_REGION:?EXPECTED_AWS_REGION is required}"
if [[ "${CUSTOMER_IAM_DISCOVERY_ONLY:-false}" != "true" ]]; then
  : "${CASTAI_ROLE_NAME:?CASTAI_ROLE_NAME is required}"
  : "${CASTAI_POLICY_ARN:?CASTAI_POLICY_ARN is required}"
  : "${CASTAI_NODE_ROLE_NAME:?CASTAI_NODE_ROLE_NAME is required}"
  : "${CASTAI_INSTANCE_PROFILE_NAME:?CASTAI_INSTANCE_PROFILE_NAME is required}"
  : "${CASTAI_CLUSTER_ID:?CASTAI_CLUSTER_ID is required in full mode}"
  expected_node_role_name="cast-${EXPECTED_EKS_CLUSTER_NAME:0:40}-eks-${CASTAI_CLUSTER_ID:0:8}"
  if [[ "$CASTAI_NODE_ROLE_NAME" != "$expected_node_role_name" ||
    "$CASTAI_INSTANCE_PROFILE_NAME" != "$expected_node_role_name" ]]; then
    echo "Error: node role and instance profile must both be named $expected_node_role_name" >&2
    echo "CAST resolves its default instance profile using this exact name." >&2
    exit 1
  fi
fi

actual_account="$(aws sts get-caller-identity --query Account --output text)"
[[ "$actual_account" == "$EXPECTED_AWS_ACCOUNT_ID" ]] || {
  echo "Error: AWS account mismatch. Expected $EXPECTED_AWS_ACCOUNT_ID, got $actual_account"
  exit 1
}

actual_cluster_ref="$(kubectl config view --minify -o jsonpath='{.contexts[0].context.cluster}')"
actual_cluster_name="${actual_cluster_ref##*/}"
actual_cluster_name="${actual_cluster_name%%.*}"
[[ "$actual_cluster_name" == "$EXPECTED_EKS_CLUSTER_NAME" ]] || {
  echo "Error: Kubernetes context mismatch. Expected $EXPECTED_EKS_CLUSTER_NAME, got $actual_cluster_name"
  exit 1
}

export CASTAI_API_URL="${CASTAI_API_URL:-https://api.cast.ai}"
export PROVIDER=eks
export INSTALL_AUTOSCALER="${INSTALL_AUTOSCALER:-true}"
export INSTALL_POD_MUTATOR="${INSTALL_POD_MUTATOR:-true}"
export INSTALL_SECURITY_AGENT="${INSTALL_SECURITY_AGENT:-true}"
export INSTALL_UMBRELLA=true
export INSTALL_WORKLOAD_AUTOSCALER="${INSTALL_WORKLOAD_AUTOSCALER:-true}"
export INSTALL_AI_OPTIMIZER_PROXY=false
export INSTALL_AI_OPTIMIZER_STORAGE=false
export INSTALL_OMNI=false
export COPY_EXTENDED_POLICIES=false
export SEND_ONBOARDING_LOGS_FEATURE_FLAG="${SEND_ONBOARDING_LOGS_FEATURE_FLAG:-false}"
export REGION="$EXPECTED_AWS_REGION"
export CLUSTER_NAME="$EXPECTED_EKS_CLUSTER_NAME"
export CUSTOM_EKS_ONBOARDING_SCRIPT="$EKS_SCRIPT"

echo "Target AWS account: $EXPECTED_AWS_ACCOUNT_ID"
echo "Target EKS cluster: $EXPECTED_EKS_CLUSTER_NAME"
echo "Target AWS region: $EXPECTED_AWS_REGION"
if [[ "${CUSTOMER_IAM_DISCOVERY_ONLY:-false}" == "true" ]]; then
  echo "Mode: discover CAST cluster ID and cluster-specific AWS principal only"
else
  echo "CAST role: $CASTAI_ROLE_NAME"
  echo "Node role/profile: $CASTAI_NODE_ROLE_NAME / $CASTAI_INSTANCE_PROFILE_NAME"
  echo "IAM mode: validate existing resources; no IAM reconciliation"
fi

bash "$STAGE1"
