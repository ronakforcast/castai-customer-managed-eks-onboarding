###############################################################################
# Customer-managed IAM validation.
#
# Each `assert` maps 1:1 to a precondition in
# `castai-eks-onboarding-customer-managed-iam.sh` lines 627-870 and to a row
# in the spec's "Platform-team validation rules" table.
#
# We use `check` blocks (Terraform 1.5+) rather than
# `resource "terraform_data" { lifecycle { precondition { ... } } }` because
# check blocks have full access to data sources and variables, while
# `lifecycle.precondition` is scoped to the resource's own arguments.
###############################################################################

check "aws_account_matches" {
  assert {
    condition     = data.aws_caller_identity.current.account_id == var.aws_account_id
    error_message = "AWS account mismatch: expected account does not match current caller identity."
  }
}

check "castai_trust_policy" {
  assert {
    condition     = contains(local.castai_trust_principals, var.castai_aws_principal_arn)
    error_message = "CAST role trust policy does not allow the expected Principal.AWS."
  }

  assert {
    condition     = contains(local.castai_trust_external_ids, var.castai_cluster_id)
    error_message = "CAST role trust policy Condition.StringEquals[\"sts:ExternalId\"] does not equal the expected cluster ID."
  }
}

check "castai_customer_policy_attached" {
  assert {
    condition     = contains(data.aws_iam_role_policy_attachments.castai.attached_policies[*].policy_arn, var.castai_policy_arn)
    error_message = "Customer-managed policy is not attached to the CAST role."
  }
}

check "castai_managed_policies_attached" {
  assert {
    condition     = alltrue([for arn in var.required_cast_role_policies : contains(data.aws_iam_role_policy_attachments.castai.attached_policies[*].policy_arn, arn)])
    error_message = "One or more required AWS managed policies are not attached to the CAST role."
  }
}

check "castai_inline_policy_exists" {
  assert {
    condition     = contains(data.aws_iam_role_policies.castai.policy_names, local.inline_policy_name)
    error_message = "Required inline policy is missing from the CAST role."
  }
}

check "node_role_trusts_ec2" {
  assert {
    condition     = contains(local.node_trust_services, "ec2.amazonaws.com")
    error_message = "Node role does not trust Principal.Service = ec2.amazonaws.com."
  }
}

check "node_role_managed_policies_attached" {
  assert {
    condition     = alltrue([for arn in var.required_node_role_policies : contains(data.aws_iam_role_policy_attachments.node.attached_policies[*].policy_arn, arn)])
    error_message = "One or more required AWS managed policies are not attached to the node role."
  }
}

check "instance_profile_contains_node_role" {
  assert {
    condition     = data.aws_iam_instance_profile.node.role_arn == data.aws_iam_role.node.arn
    error_message = "Instance profile does not contain the expected node role."
  }
}

check "eks_access_entry_present_in_api_mode" {
  assert {
    condition     = !local.access_entry || length(data.aws_eks_access_entry.node) == 1
    error_message = "Cluster is in API auth mode but no EKS access entry exists for the node role."
  }
}

check "node_role_name_pattern" {
  assert {
    condition     = var.castai_node_role_name == local.expected_node_role_name
    error_message = "Node role name does not match the required CAST pattern (cast-<cluster:0:40>-eks-<cluster_id:0:8>)."
  }

  assert {
    condition     = var.castai_instance_profile_name == local.expected_node_role_name
    error_message = "Instance profile name does not match the required CAST pattern (must equal the node role name)."
  }
}
