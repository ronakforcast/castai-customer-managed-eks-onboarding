#!/bin/bash
set -euo pipefail

: "${AWS_ACCOUNT_ID:?required}"
: "${AWS_REGION:?required}"
: "${EKS_CLUSTER_NAME:?required}"
: "${EKS_VPC_ID:?required}"
: "${CASTAI_CLUSTER_ID:?required}"
: "${CASTAI_AWS_PRINCIPAL_ARN:?required}"

CASTAI_ROLE_NAME="${CASTAI_ROLE_NAME:-castai-eks-${EKS_CLUSTER_NAME}}"
CASTAI_POLICY_NAME="${CASTAI_POLICY_NAME:-CastEKSPolicy-${EKS_CLUSTER_NAME}}"
EXPECTED_CASTAI_NODE_ROLE_NAME="cast-${EKS_CLUSTER_NAME:0:40}-eks-${CASTAI_CLUSTER_ID:0:8}"
CASTAI_NODE_ROLE_NAME="${CASTAI_NODE_ROLE_NAME:-$EXPECTED_CASTAI_NODE_ROLE_NAME}"
CASTAI_INSTANCE_PROFILE_NAME="${CASTAI_INSTANCE_PROFILE_NAME:-$EXPECTED_CASTAI_NODE_ROLE_NAME}"
CASTAI_POLICY_ARN="arn:aws:iam::${AWS_ACCOUNT_ID}:policy/${CASTAI_POLICY_NAME}"

if [[ "$CASTAI_NODE_ROLE_NAME" != "$EXPECTED_CASTAI_NODE_ROLE_NAME" ||
  "$CASTAI_INSTANCE_PROFILE_NAME" != "$EXPECTED_CASTAI_NODE_ROLE_NAME" ]]; then
  echo "Error: CAST resolves the default node instance profile by name." >&2
  echo "Both CASTAI_NODE_ROLE_NAME and CASTAI_INSTANCE_PROFILE_NAME must be: $EXPECTED_CASTAI_NODE_ROLE_NAME" >&2
  exit 1
fi

actual_account=$(aws sts get-caller-identity --query Account --output text)
[[ "$actual_account" == "$AWS_ACCOUNT_ID" ]] || { echo "Wrong AWS account: $actual_account"; exit 1; }
aws eks describe-cluster --name "$EKS_CLUSTER_NAME" --region "$AWS_REGION" >/dev/null

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/castai-iam.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT

jq -n --arg principal "$CASTAI_AWS_PRINCIPAL_ARN" --arg external "$CASTAI_CLUSTER_ID" '{
  Version:"2012-10-17", Statement:[{Effect:"Allow",Principal:{AWS:$principal},Action:"sts:AssumeRole",Condition:{StringEquals:{"sts:ExternalId":$external}}}]
}' >"$work_dir/cast-trust.json"

jq -n '{Version:"2012-10-17",Statement:[{Effect:"Allow",Principal:{Service:"ec2.amazonaws.com"},Action:"sts:AssumeRole"}]}' >"$work_dir/node-trust.json"

jq -n --arg account "$AWS_ACCOUNT_ID" '{Version:"2012-10-17",Statement:[
 {Sid:"PassRoleEC2",Effect:"Allow",Action:"iam:PassRole",Resource:"arn:aws:iam::*:role/*",Condition:{StringEquals:{"iam:PassedToService":"ec2.amazonaws.com"}}},
 {Sid:"PassRoleEKS",Effect:"Allow",Action:"iam:PassRole",Resource:"arn:aws:iam::*:role/*",Condition:{StringEquals:{"iam:PassedToService":"eks.amazonaws.com"}}},
 {Sid:"NonResourcePermissions",Effect:"Allow",Action:["iam:CreateServiceLinkedRole","ec2:CreateTags","ec2:DeleteKeyPair","ec2:DescribeCapacityReservations","ec2:ImportKeyPair"],Resource:"*"},
 {Sid:"RunInstancesPermissions",Effect:"Allow",Action:"ec2:RunInstances",Resource:["arn:aws:ec2:*:"+$account+":capacity-reservation/*","arn:aws:ec2:*:"+$account+":key-pair/*","arn:aws:ec2:*:"+$account+":network-interface/*","arn:aws:ec2:*:"+$account+":security-group/*","arn:aws:ec2:*:"+$account+":volume/*","arn:aws:ec2:*::image/*"]}
]}' >"$work_dir/cast-policy.json"

jq -n --arg account "$AWS_ACCOUNT_ID" --arg region "$AWS_REGION" --arg cluster "$EKS_CLUSTER_NAME" --arg vpc "$EKS_VPC_ID" '{Version:"2012-10-17",Statement:[
 {Sid:"RunInstancesTagRestriction",Effect:"Allow",Action:"ec2:RunInstances",Resource:("arn:aws:ec2:"+$region+":"+$account+":instance/*"),Condition:{StringEquals:{("aws:RequestTag/kubernetes.io/cluster/"+$cluster):"owned"}}},
 {Sid:"RunInstancesVpcRestriction",Effect:"Allow",Action:"ec2:RunInstances",Resource:("arn:aws:ec2:"+$region+":"+$account+":subnet/*"),Condition:{StringEquals:{"ec2:Vpc":("arn:aws:ec2:"+$region+":"+$account+":vpc/"+$vpc)}}},
 {Sid:"InstanceActionsTagRestriction",Effect:"Allow",Action:["ec2:TerminateInstances","ec2:StartInstances","ec2:StopInstances","ec2:CreateTags"],Resource:("arn:aws:ec2:"+$region+":"+$account+":instance/*"),Condition:{StringEquals:{("ec2:ResourceTag/kubernetes.io/cluster/"+$cluster):["owned","shared"]}}},
 {Sid:"AutoscalingActionsTagRestriction",Effect:"Allow",Action:["autoscaling:UpdateAutoScalingGroup","autoscaling:CreateAutoScalingGroup","autoscaling:DeleteAutoScalingGroup","autoscaling:SuspendProcesses","autoscaling:ResumeProcesses","autoscaling:TerminateInstanceInAutoScalingGroup"],Resource:("arn:aws:autoscaling:"+$region+":"+$account+":autoScalingGroup:*:autoScalingGroupName/*"),Condition:{StringEquals:{("autoscaling:ResourceTag/kubernetes.io/cluster/"+$cluster):["owned","shared"]}}},
 {Sid:"EKS",Effect:"Allow",Action:["eks:Describe*","eks:List*","eks:TagResource","eks:UntagResource","eks:CreateNodegroup","eks:DeleteNodegroup"],Resource:[("arn:aws:eks:"+$region+":"+$account+":cluster/"+$cluster),("arn:aws:eks:"+$region+":"+$account+":nodegroup/"+$cluster+"/*/*")]},
 {Sid:"CreateLaunchTemplateWithTag",Effect:"Allow",Action:"ec2:CreateLaunchTemplate",Resource:"*",Condition:{StringEquals:{("aws:RequestTag/kubernetes.io/cluster/"+$cluster):"owned"}}},
 {Sid:"ManageLaunchTemplatesAndCreateNodeGroupWithLaunchTemplate",Effect:"Allow",Action:["ec2:DescribeLaunchTemplates","ec2:DeleteLaunchTemplate","ec2:CreateLaunchTemplateVersion","ec2:DescribeLaunchTemplateVersions"],Resource:"*",Condition:{StringEquals:{("aws:ResourceTag/kubernetes.io/cluster/"+$cluster):"owned"}}},
 {Sid:"RunInstancesForEKSNodegroups",Effect:"Allow",Action:"ec2:RunInstances",Resource:"arn:aws:ec2:*:*:launch-template/*",Condition:{StringEquals:{("aws:ResourceTag/kubernetes.io/cluster/"+$cluster):"owned"}}}
]}' >"$work_dir/cast-inline-policy.json"

aws iam create-role --role-name "$CASTAI_ROLE_NAME" --assume-role-policy-document "file://$work_dir/cast-trust.json"
aws iam create-policy --policy-name "$CASTAI_POLICY_NAME" --policy-document "file://$work_dir/cast-policy.json"
aws iam attach-role-policy --role-name "$CASTAI_ROLE_NAME" --policy-arn "$CASTAI_POLICY_ARN"
aws iam attach-role-policy --role-name "$CASTAI_ROLE_NAME" --policy-arn arn:aws:iam::aws:policy/AmazonEC2ReadOnlyAccess
aws iam attach-role-policy --role-name "$CASTAI_ROLE_NAME" --policy-arn arn:aws:iam::aws:policy/IAMReadOnlyAccess
aws iam put-role-policy --role-name "$CASTAI_ROLE_NAME" --policy-name "castai-user-policy-${EKS_CLUSTER_NAME}" --policy-document "file://$work_dir/cast-inline-policy.json"

aws iam create-role --role-name "$CASTAI_NODE_ROLE_NAME" --assume-role-policy-document "file://$work_dir/node-trust.json"
for policy in AmazonEKSWorkerNodePolicy AmazonEC2ContainerRegistryReadOnly AmazonEKS_CNI_Policy; do
  aws iam attach-role-policy --role-name "$CASTAI_NODE_ROLE_NAME" --policy-arn "arn:aws:iam::aws:policy/$policy"
done
aws iam create-instance-profile --instance-profile-name "$CASTAI_INSTANCE_PROFILE_NAME"
aws iam add-role-to-instance-profile --instance-profile-name "$CASTAI_INSTANCE_PROFILE_NAME" --role-name "$CASTAI_NODE_ROLE_NAME"

auth_mode=$(aws eks describe-cluster --name "$EKS_CLUSTER_NAME" --region "$AWS_REGION" --query 'cluster.accessConfig.authenticationMode' --output text)
if [[ "$auth_mode" == *API* ]]; then
  node_role_arn="arn:aws:iam::${AWS_ACCOUNT_ID}:role/${CASTAI_NODE_ROLE_NAME}"
  access_entry_created=false
  for attempt in 1 2 3 4 5; do
    if aws eks create-access-entry --cluster-name "$EKS_CLUSTER_NAME" --region "$AWS_REGION" --principal-arn "$node_role_arn" --type EC2_LINUX; then
      access_entry_created=true
      break
    fi
    if aws eks describe-access-entry --cluster-name "$EKS_CLUSTER_NAME" --region "$AWS_REGION" --principal-arn "$node_role_arn" >/dev/null 2>&1; then
      access_entry_created=true
      break
    fi
    if (( attempt < 5 )); then
      delay=$((2 ** attempt))
      echo "IAM role is not yet visible to EKS; retrying access entry in ${delay}s (attempt $attempt of 5)..." >&2
      sleep "$delay"
    fi
  done
  [[ "$access_entry_created" == true ]] || {
    echo "Error: EKS access entry could not be created after 5 attempts: $node_role_arn" >&2
    exit 1
  }
else
  echo "CONFIG_MAP-only cluster: add the node role to aws-auth as documented in README.md"
fi

printf 'CASTAI_ROLE_NAME=%s\nCASTAI_POLICY_ARN=%s\nCASTAI_NODE_ROLE_NAME=%s\nCASTAI_INSTANCE_PROFILE_NAME=%s\n' \
  "$CASTAI_ROLE_NAME" "$CASTAI_POLICY_ARN" "$CASTAI_NODE_ROLE_NAME" "$CASTAI_INSTANCE_PROFILE_NAME"
