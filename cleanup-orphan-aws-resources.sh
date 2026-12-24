#!/bin/bash

set -e

function get_owned_elbsv1() {
  FILTER="$@"
  local names
  names=$(aws elb describe-load-balancers --query "LoadBalancerDescriptions[*].LoadBalancerName" --output text)
  [[ -n "${names}" ]] || return 0
  aws elb describe-tags \
    --load-balancer-names ${names} \
    --query "TagDescriptions[?Tags[?${FILTER}]].LoadBalancerName" \
    --output text
}

function get_owned_elbsv2() {
  FILTER="$@"
  local arns
  arns=$(aws elbv2 describe-load-balancers --query "LoadBalancers[*].LoadBalancerArn" --output text)
  [[ -n "${arns}" ]] || return 0
  aws elbv2 describe-tags \
    --resource-arns ${arns} \
    --query "TagDescriptions[?Tags[?${FILTER}]].ResourceArn" \
    --output text
}

function get_owned_targetgroups() {
  FILTER="$@"
  local arns
  arns=$(aws elbv2 describe-target-groups --query "TargetGroups[*].TargetGroupArn" --output text)
  [[ -n "${arns}" ]] || return 0
  aws elbv2 describe-tags \
    --resource-arns ${arns} \
    --query "TagDescriptions[?Tags[?${FILTER}]].ResourceArn" \
    --output text
}

function get_owned_sgs() {
  # security groups tagged by the cloud controller (kubernetes.io/cluster) and by
  # the AWS load balancer controller (elbv2.k8s.aws/cluster)
  {
    aws ec2 describe-security-groups \
      --filters Name=tag:kubernetes.io/cluster/${CLUSTER_NAME},Values=owned \
      --query "SecurityGroups[*].GroupId" --output text
    aws ec2 describe-security-groups \
      --filters Name=tag:elbv2.k8s.aws/cluster,Values=${CLUSTER_NAME} \
      --query "SecurityGroups[*].GroupId" --output text
  } | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//'
}

function get_owned_default_sg() {
  aws ec2 describe-security-groups \
    --filters Name=tag:kubernetes.io/cluster/${CLUSTER_NAME},Values=owned Name=tag:Name,Values=${CLUSTER_NAME}-default-sg \
    --query "SecurityGroups[*].GroupId" \
    --output text
}

function delete_owned_s3_buckets() {
  for bucket in $(aws s3api list-buckets --query "Buckets[?starts_with(Name, '${CLUSTER_NAME}-image-registry')].Name" --output text); do
    result=$(aws s3api get-bucket-tagging --bucket ${bucket} --query "TagSet[?Key == 'kubernetes.io/cluster/${CLUSTER_NAME}'] | [0].Value")
    if [[ "$result" == '"owned"' ]]; then
      echo "Deleting ${bucket}"
      aws s3 rm "s3://${bucket}" --recursive --only-show-errors
      aws s3api delete-bucket --bucket ${bucket}
    fi
  done
}

function delete_list_of_resources() {
  local AWSCMD=${2}
  local RESOURCES=($(echo ${3} | tr -s ' '))
  for RESOURCE in "${RESOURCES[@]}"; do
    echo "Deleting resource ${1}: ${RESOURCE}"
    eval "${AWSCMD} ${RESOURCE}"
  done
}

command -v aws >/dev/null || { echo "aws CLI not found"; exit 1; }

if [[ -n "${CLEANUP_ROLE_ARN:-}" ]]; then
  eval "$(aws sts assume-role --role-arn "${CLEANUP_ROLE_ARN}" --role-session-name hostedcluster-cleanup \
    --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' --output text |
    awk '{print "export AWS_ACCESS_KEY_ID="$1" AWS_SECRET_ACCESS_KEY="$2" AWS_SESSION_TOKEN="$3}')"
fi

test -n "${1}" || (echo "You must provide the cluster name as first arg" && exit -1)
CLUSTER_NAME=${1}
FILTER="(Key=='kubernetes.io/cluster/${CLUSTER_NAME}' && Value=='owned') || (Key=='elbv2.k8s.aws/cluster' && Value=='${CLUSTER_NAME}')"

# Classic load balancers
CLASSIC_ELBs=$(get_owned_elbsv1 ${FILTER})
if [[ -n "${CLASSIC_ELBs}" ]]; then
  echo "Deleting Classic ELBs: ${CLASSIC_ELBs}"
  delete_list_of_resources "ClassicELB" "aws elb delete-load-balancer --load-balancer-name" "${CLASSIC_ELBs}"
fi
while [[ -n "$(get_owned_elbsv1 ${FILTER})" ]]; do sleep 10; done

# V2 load balancers
V2_ELBs=$(get_owned_elbsv2 ${FILTER})
if [[ -n "${V2_ELBs}" ]]; then
  echo "Deleting V2 ELBs: ${V2_ELBs}"
  delete_list_of_resources "ELBv2" "aws elbv2 delete-load-balancer --load-balancer-arn" "${V2_ELBs}"
fi
while [[ -n "$(get_owned_elbsv2 ${FILTER})" ]]; do sleep 10; done

# Target groups
TARGET_GROUPs=$(get_owned_targetgroups ${FILTER})
if [[ -n "${TARGET_GROUPs}" ]]; then
  echo "Deleting TargetGroups: ${TARGET_GROUPs}"
  delete_list_of_resources "TargetGroup" "aws elbv2 delete-target-group --target-group-arn" "${TARGET_GROUPs}"
fi
while [[ -n "$(get_owned_targetgroups ${FILTER})" ]]; do sleep 10; done

# VPC endpoints (a failed PrivateLink attempt leaves a rejected endpoint behind)
VPCEs=$(aws ec2 describe-vpc-endpoints --filters Name=tag:kubernetes.io/cluster/${CLUSTER_NAME},Values=owned --query "VpcEndpoints[*].VpcEndpointId" --output text)
if [[ -n "${VPCEs}" ]]; then
  echo "Deleting VPC endpoints: ${VPCEs}"
  aws ec2 delete-vpc-endpoints --vpc-endpoint-ids ${VPCEs} >/dev/null
  # their network interfaces keep the security groups in use until they are gone
  while [[ -n "$(aws ec2 describe-vpc-endpoints --vpc-endpoint-ids ${VPCEs} --query "VpcEndpoints[?State!='deleted'].VpcEndpointId" --output text 2>/dev/null)" ]]; do sleep 10; done
fi

# Security groups
SGs=$(get_owned_default_sg)
if [[ -n "${SGs}" ]]; then
  echo "Deleting Default SecurityGroup: ${SGs}"
  delete_list_of_resources "SecurityGroup" "aws ec2 delete-security-group --group-id" "${SGs}"
fi
while [[ -n "$(get_owned_default_sg)" ]]; do sleep 10; done

SGs=$(get_owned_sgs)
if [[ -n "${SGs}" ]]; then
  echo "Deleting SecurityGroups: ${SGs}"
  delete_list_of_resources "SecurityGroup" "aws ec2 delete-security-group --group-id" "${SGs}"
fi
while [[ -n "$(get_owned_sgs)" ]]; do sleep 10; done

# S3 registry bucket
delete_owned_s3_buckets
