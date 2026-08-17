import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";

const expectedHash =
  "61dfa34f66ad3b1142d2333966b393d9816a658093562dbf3d2c607918914a8e";
const source = readFileSync(0, "utf8");
const actualHash = createHash("sha256").update(source).digest("hex");

if (actualHash !== expectedHash) {
  throw new Error(
    `Refusing to patch unexpected upstream script: expected ${expectedHash}, got ${actualHash}`,
  );
}

const startMarker =
  "  ROLE_NAME=cast-eks-${CLUSTER_NAME:0:30}-cluster-role-${CASTAI_CLUSTER_ID:0:8}";
const endMarker = '  echo "Installing autoscaler cluster components"';
const start = source.indexOf(startMarker);
const end = source.indexOf(endMarker, start);

if (start < 0 || end < 0) {
  throw new Error("Pinned IAM block markers were not found");
}

const replacement = String.raw`  # Customer-managed IAM mode.
  # The security team creates and owns every IAM object. This script only
  # validates those objects and never invokes an IAM mutation.
  : "\${CASTAI_ROLE_NAME:?CASTAI_ROLE_NAME is required}"
  : "\${CASTAI_POLICY_ARN:?CASTAI_POLICY_ARN is required}"
  : "\${CASTAI_NODE_ROLE_NAME:?CASTAI_NODE_ROLE_NAME is required}"
  : "\${CASTAI_INSTANCE_PROFILE_NAME:?CASTAI_INSTANCE_PROFILE_NAME is required}"
  : "\${EXPECTED_AWS_ACCOUNT_ID:?EXPECTED_AWS_ACCOUNT_ID is required}"

  EXPECTED_NODE_ROLE_NAME="cast-\${CLUSTER_NAME:0:40}-eks-\${CASTAI_CLUSTER_ID:0:8}"
  if [[ "$CASTAI_NODE_ROLE_NAME" != "$EXPECTED_NODE_ROLE_NAME" ||
    "$CASTAI_INSTANCE_PROFILE_NAME" != "$EXPECTED_NODE_ROLE_NAME" ]]; then
    echo "Error: node role and instance profile must both be named $EXPECTED_NODE_ROLE_NAME"
    echo "CAST resolves its default instance profile using this exact name."
    exit 1
  fi

  if is_true "\${INSTALL_AI_OPTIMIZER_PROXY:-false}" ||
    is_true "\${INSTALL_AI_OPTIMIZER_STORAGE:-false}"; then
    echo "Error: AI Optimizer storage onboarding contains separate IAM mutations and is not supported by this IAM-safe script"
    exit 1
  fi
  if is_true "\${INSTALL_OMNI:-false}"; then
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
  for required_policy in "\${required_cast_policies[@]}"; do
    if ! echo "$ATTACHED_CAST_POLICIES" | jq -e --arg arn "$required_policy" '
      .AttachedPolicies | any(.PolicyArn == $arn)
    ' >/dev/null; then
      echo "Error: required CAST role policy is missing from $ROLE_NAME: $required_policy"
      exit 1
    fi
  done
  aws iam get-role-policy --role-name "$ROLE_NAME" --policy-name "castai-user-policy-\${CLUSTER_NAME}" >/dev/null || {
    echo "Error: required inline policy is missing: castai-user-policy-\${CLUSTER_NAME}"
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
  for required_policy in "\${required_node_policies[@]}"; do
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

`;
const normalizedReplacement = replacement.replaceAll("\\${", "${");

const banner = `# CUSTOMER-MANAGED IAM PATCH
# Upstream SHA-256: ${expectedHash}
# Generated deterministically by scripts/build_customer_managed_iam_legacy.mjs
# IAM resources are validated read-only and never reconciled by this script.
`;

const patched =
  source.slice(0, start) + normalizedReplacement + source.slice(end);
process.stdout.write(patched.replace("#!/bin/bash\n", "#!/bin/bash\n" + banner));
