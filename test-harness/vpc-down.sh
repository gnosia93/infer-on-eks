#!/bin/bash
# Delete everything tagged Project=infer-on-eks created by vpc-up.sh. Run after the EKS cluster is deleted.
set -uo pipefail
export AWS_REGION=ap-northeast-2
VPC=$(aws ec2 describe-vpcs --filters Name=tag:Name,Values=infer-on-eks Name=tag:Project,Values=infer-on-eks --query 'Vpcs[0].VpcId' --output text)
[ "$VPC" = "None" ] && { echo "no vpc"; exit 0; }
echo "VPC=$VPC"
for e in $(aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$VPC --query 'VpcEndpoints[].VpcEndpointId' --output text); do aws ec2 delete-vpc-endpoints --vpc-endpoint-ids $e >/dev/null; done
for n in $(aws ec2 describe-nat-gateways --filter Name=vpc-id,Values=$VPC Name=state,Values=available,pending --query 'NatGateways[].NatGatewayId' --output text); do aws ec2 delete-nat-gateway --nat-gateway-id $n >/dev/null; aws ec2 wait nat-gateway-deleted --nat-gateway-ids $n; done
for a in $(aws ec2 describe-addresses --filters Name=tag:Project,Values=infer-on-eks --query 'Addresses[].AllocationId' --output text); do aws ec2 release-address --allocation-id $a; done
for i in $(aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values=$VPC --query 'InternetGateways[].InternetGatewayId' --output text); do aws ec2 detach-internet-gateway --internet-gateway-id $i --vpc-id $VPC; aws ec2 delete-internet-gateway --internet-gateway-id $i; done
for s in $(aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC --query 'Subnets[].SubnetId' --output text); do aws ec2 delete-subnet --subnet-id $s; done
for r in $(aws ec2 describe-route-tables --filters Name=vpc-id,Values=$VPC --query 'RouteTables[?length(Associations[?Main]) == `0`].RouteTableId' --output text); do aws ec2 delete-route-table --route-table-id $r; done
for g in $(aws ec2 describe-security-groups --filters Name=vpc-id,Values=$VPC --query 'SecurityGroups[?GroupName!=`default`].GroupId' --output text); do aws ec2 delete-security-group --group-id $g; done
aws ec2 delete-vpc --vpc-id $VPC && echo "deleted $VPC"
