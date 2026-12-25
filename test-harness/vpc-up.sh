#!/bin/bash
# Recreate the network part of cf/inf-vpc.yaml (no VS Code server, no IAM role) with the same names/tags.
set -euo pipefail
export AWS_REGION=ap-northeast-2
C=infer-on-eks
TAG="ResourceType=%s,Tags=[{Key=Project,Value=$C},{Key=Name,Value=%s}%s]"
spec() { printf "$TAG" "$1" "$2" "${3:-}"; }

AZ1=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)
AZ2=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[1].ZoneName' --output text)

VPC=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --tag-specifications "$(spec vpc $C)" --query Vpc.VpcId --output text)
aws ec2 wait vpc-available --vpc-ids $VPC
aws ec2 modify-vpc-attribute --vpc-id $VPC --enable-dns-support
aws ec2 modify-vpc-attribute --vpc-id $VPC --enable-dns-hostnames
IGW=$(aws ec2 create-internet-gateway --tag-specifications "$(spec internet-gateway $C-igw)" --query InternetGateway.InternetGatewayId --output text)
aws ec2 attach-internet-gateway --vpc-id $VPC --internet-gateway-id $IGW

PUBTAGS=",{Key=kubernetes.io/role/elb,Value=1},{Key=kubernetes.io/cluster/$C,Value=owned}"
PRIVTAGS=",{Key=karpenter.sh/discovery,Value=$C},{Key=kubernetes.io/role/internal-elb,Value=1}"
mk() { aws ec2 create-subnet --vpc-id $VPC --cidr-block $1 --availability-zone $2 --tag-specifications "$(spec subnet $3 "$4")" --query Subnet.SubnetId --output text; }
PUB1=$(mk 10.0.0.0/24 $AZ1 IOE-pub-subnet-1 "$PUBTAGS")
PUB2=$(mk 10.0.1.0/24 $AZ2 IOE-pub-subnet-2 "$PUBTAGS")
PRIV1=$(mk 10.0.10.0/24 $AZ1 IOE-priv-subnet-1 "$PRIVTAGS")
PRIV2=$(mk 10.0.11.0/24 $AZ2 IOE-priv-subnet-2 "$PRIVTAGS")
for s in $PUB1 $PUB2; do aws ec2 modify-subnet-attribute --subnet-id $s --map-public-ip-on-launch; done

EIP=$(aws ec2 allocate-address --domain vpc --tag-specifications "$(spec elastic-ip $C-nat-eip)" --query AllocationId --output text)
NAT=$(aws ec2 create-nat-gateway --subnet-id $PUB1 --allocation-id $EIP --tag-specifications "$(spec natgateway $C-nat)" --query NatGateway.NatGatewayId --output text)

PUBRT=$(aws ec2 create-route-table --vpc-id $VPC --tag-specifications "$(spec route-table $C-public-rt)" --query RouteTable.RouteTableId --output text)
PRIVRT=$(aws ec2 create-route-table --vpc-id $VPC --tag-specifications "$(spec route-table $C-private-rt)" --query RouteTable.RouteTableId --output text)
aws ec2 create-route --route-table-id $PUBRT --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW >/dev/null
for s in $PUB1 $PUB2; do aws ec2 associate-route-table --route-table-id $PUBRT --subnet-id $s >/dev/null; done
for s in $PRIV1 $PRIV2; do aws ec2 associate-route-table --route-table-id $PRIVRT --subnet-id $s >/dev/null; done
aws ec2 create-vpc-endpoint --vpc-id $VPC --service-name com.amazonaws.$AWS_REGION.s3 --vpc-endpoint-type Gateway \
  --route-table-ids $PUBRT $PRIVRT --tag-specifications "$(spec vpc-endpoint $C-s3-endpoint)" >/dev/null

aws ec2 wait nat-gateway-available --nat-gateway-ids $NAT
aws ec2 create-route --route-table-id $PRIVRT --destination-cidr-block 0.0.0.0/0 --nat-gateway-id $NAT >/dev/null
echo "VPC=$VPC NAT=$NAT PUB=$PUB1,$PUB2 PRIV=$PRIV1,$PRIV2"
