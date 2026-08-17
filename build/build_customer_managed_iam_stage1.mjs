import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";

const expectedHash =
  "1b8c72fce77a8e1d111ac5e97e0d4ca28cec6c896225d66d7e8a8c75ea303306";
const source = readFileSync(0, "utf8");
const actualHash = createHash("sha256").update(source).digest("hex");

if (actualHash !== expectedHash) {
  throw new Error(
    `Refusing to patch unexpected stage-1 script: expected ${expectedHash}, got ${actualHash}`,
  );
}

const marker = 'echo "Starting onboarding script."\nbash -c "$script"';
if (!source.includes(marker)) {
  throw new Error("Pinned stage-1 execution marker was not found");
}

const replacement = String.raw`if [[ "\${CUSTOMER_IAM_DISCOVERY_ONLY:-false}" == "true" ]]; then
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
: "\${CUSTOM_EKS_ONBOARDING_SCRIPT:?CUSTOM_EKS_ONBOARDING_SCRIPT is required}"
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
bash -c "$patched_wrapper"`;
const normalizedReplacement = replacement.replaceAll("\\${", "${");

const patched = source.replace(marker, normalizedReplacement);
const banner = `# CUSTOMER-MANAGED IAM STAGE-1 PATCH
# Upstream SHA-256: ${expectedHash}
# Routes the generated credentials wrapper to a pinned local EKS script.
`;
process.stdout.write(
  patched.replace("#!/bin/bash\n", "#!/bin/bash\n" + banner),
);
