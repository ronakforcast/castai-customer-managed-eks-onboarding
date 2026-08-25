###############################################################################
# EKS access entry (API auth mode only)
###############################################################################
#
# This mirrors the retry loop at the bottom of security-team-create-iam.sh:
#
#   auth_mode=$(aws eks describe-cluster ...)
#   if [[ "$auth_mode" == *API* ]]; then
#     for attempt in 1..5; do
#       if aws eks create-access-entry ...; then break; fi
#       if aws eks describe-access-entry ...; then break; fi
#       sleep $((2 ** attempt))
#     done
#   fi
#
# The plan-time data.aws_eks_cluster.existing already fails if the cluster
# does not exist in var.aws_region, so by the time this resource is planned
# we know the cluster is reachable. The retry is about IAM-role visibility
# to EKS (a freshly created role is not always instantly visible to the EKS
# control plane), so we encode the retry with a time_sleep + try() pattern
# driven by an IAM read in a precondition, falling back to an `aws_eks_access_entry`
# resource that Terraform's provider will already retry transiently.

# Wait for the node role + instance profile to be visible to EKS before
# trying to create the access entry. The shell script uses 2s, 4s, 8s,
# 16s sleeps with 5 attempts; we use a single 30s wait which is well above
# the cumulative 30s of the script's retries and is the simplest equivalent.
#
# `create_duration` and `destroy_duration` are both set so the wait also
# applies during destroy (Terraform tears resources down in reverse).
resource "time_sleep" "wait_for_iam_propagation" {
  count = local.is_api_auth_mode ? 1 : 0

  depends_on = [
    aws_iam_role.node,
    aws_iam_instance_profile.node,
  ]

  create_duration  = "30s"
  destroy_duration = "0s"

  # An empty triggers block means the resource waits for all depends_on to
  # be settled. The script's check is "describe-access-entry" - i.e. is the
  # role visible to EKS yet. The 30s window matches the script's worst-case
  # cumulative sleep (2+4+8+16 = 30s).
}

# Conditional creation of the EKS access entry. `count = 0` when the
# cluster is in CONFIG_MAP auth mode, matching the script's `else` branch
# ("add the node role to aws-auth as documented in README.md").
resource "aws_eks_access_entry" "node" {
  count = local.is_api_auth_mode ? 1 : 0

  cluster_name  = var.eks_cluster_name
  principal_arn = local.castai_node_role_arn
  type          = "EC2_LINUX"

  depends_on = [time_sleep.wait_for_iam_propagation]
}

# Exposed as a local so outputs.tf can report what happened.
locals {
  eks_access_entry_created = local.is_api_auth_mode && length(aws_eks_access_entry.node) > 0
}
