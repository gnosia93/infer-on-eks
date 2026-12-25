## 사전 준비 ##

X86VsCode 서버에 웹으로 접속한 후, 터미널을 열어 kubectl, eksctl, helm 을 설치한다. (VS Code 패스워드는 inf!@#c 이다)
별다른 코멘트가 없다면 모든 작업은 ioe-x86-code 웹환경의 터미널에서 수행한다. 
![](https://github.com/gnosia93/training-on-eks/blob/main/chapter/images/code-server.png)
 
#### 1. 툴 설치 #### 
```
ARCH=amd64     
PLATFORM=$(uname -s)_$ARCH

curl -O https://s3.us-west-2.amazonaws.com/amazon-eks/1.33.3/2025-08-03/bin/linux/$ARCH/kubectl
chmod +x ./kubectl
mkdir -p $HOME/bin && cp ./kubectl $HOME/bin/kubectl && export PATH=$HOME/bin:$PATH
echo 'export PATH=$HOME/bin:$PATH' >> ~/.bashrc

curl -sLO "https://github.com/eksctl-io/eksctl/releases/latest/download/eksctl_$PLATFORM.tar.gz"

tar -xzf eksctl_$PLATFORM.tar.gz -C /tmp && rm eksctl_$PLATFORM.tar.gz
sudo install -m 0755 /tmp/eksctl /usr/local/bin && rm /tmp/eksctl

curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4
sh get_helm.sh

curl --silent --location "https://github.com/derailed/k9s/releases/latest/download/k9s_Linux_${ARCH}.tar.gz" | tar xz -C /tmp
sudo mv /tmp/k9s /usr/local/bin/

kubectl version --client
eksctl version
helm version
k9s version
```

#### 2. eks-node-viewer 설치 ####
```
sudo dnf update -y
sudo dnf install golang -y

# 설치 확인 (v1.11 이상 필요)
go version
go install github.com/awslabs/eks-node-viewer/cmd/eks-node-viewer@latest

echo 'export PATH=$PATH:$(go env GOPATH)/bin' >> ~/.bashrc
source ~/.bashrc
```
go 컴파일 과정에서 다소 시간이 소요된다.


#### 3. 허깅페이스 CLI 설치 ####
```
sudo dnf install -y python3.12 python3.12-pip
python3.12 -m pip install --user -U huggingface_hub
hf version
```

## EKS 클러스터 생성하기 ##

### 1. 환경 설정 ###
```
export AWS_REGION=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].RegionName' --output text)
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export CLUSTER_NAME="infer-on-eks"
export K8S_VERSION="1.34"
export KARPENTER_VERSION="1.8.1"
export VPC_ID=$(aws ec2 describe-vpcs --filters Name=tag:Name,Values="${CLUSTER_NAME}" --query "Vpcs[].VpcId" --output text)

echo "AWS Region: $AWS_REGION"
echo "AWS Account ID: $AWS_ACCOUNT_ID"
echo "Cluster Name: $CLUSTER_NAME"
echo "EKS Version: $K8S_VERSION"
echo "Karpenter Version: $KARPENTER_VERSION"
echo "VPC ID: $VPC_ID"
```

### 2. 서브넷 식별 ###
클러스터의 데이터 플레인(워커노드들)은 아래의 프라이빗 서브넷에 위치하게 된다. 
```
aws ec2 describe-subnets \
    --filters "Name=tag:Name,Values=IOE-priv-subnet-*" "Name=vpc-id,Values=${VPC_ID}" \
    --query "Subnets[*].{ID:SubnetId, AZ:AvailabilityZone, Name:Tags[?Key=='Name']|[0].Value}" \
    --output table

SUBNET_IDS=$(aws ec2 describe-subnets \
    --filters "Name=tag:Name,Values=IOE-priv-subnet-*" "Name=vpc-id,Values=${VPC_ID}" \
    --query "Subnets[*].{ID:SubnetId, AZ:AvailabilityZone}" \
    --output text)

if [ -z "$SUBNET_IDS" ]; then
    echo "에러: VPC ${VPC_ID} 에 서브넷이 존재하지 않습니다.."
fi

# YAML 형식에 맞게 동적 문자열 생성 (각 ID 뒤에 ": {}" 추가 및 앞쪽 Identation과 줄바꿈)
SUBNET_YAML=""
if [ -f SUBNET_IDS ]; then
    rm SUBNET_IDS
fi
echo "$SUBNET_IDS" | while read -r az subnet_id;
do
    echo "      ${az}: { id: ${subnet_id} }" >> SUBNET_IDS
done
```

### 3. 클러스터 생성 ### 
클러스터 생성 완료까지 약 20 ~ 30분 정도의 시간이 소요된다.
```
cat > cluster.yaml <<EOF 
---
apiVersion: eksctl.io/v1alpha5
kind: ClusterConfig
metadata:
  name: "${CLUSTER_NAME}"
  version: "${K8S_VERSION}"
  region: "${AWS_REGION}"

vpc:
  id: "${VPC_ID}"                    
  subnets:
    private:                                 # 프라이빗 서브넷에 데이터플레인 설치
$(cat SUBNET_IDS)

addons:
  - name: vpc-cni
    podIdentityAssociations:
      - serviceAccountName: aws-node
        namespace: kube-system
        permissionPolicyARNs: 
          - arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy
  - name: eks-pod-identity-agent
  - name: metrics-server
  - name: kube-proxy
  - name: coredns
  - name: aws-ebs-csi-driver                   

managedNodeGroups:                           # 관리형 노드 그룹
  - name: ng-x86
    instanceType: c6i.2xlarge
    minSize: 2
    maxSize: 2
    desiredCapacity: 2
    amiFamily: AmazonLinux2023
    privateNetworking: true           		 # 이 노드 그룹이 PRIVATE 서브넷만 사용하도록 지정합니다. 
    iam:
      withAddonPolicies:
        ebs: true                     		 # EBS CSI 드라이버가 작동하기 위한 IAM 권한 부여

iam:
  withOIDC: true 

karpenter:
  version: "${KARPENTER_VERSION}"
  withSpotInterruptionQueue: true
EOF
```
```
eksctl create cluster -f cluster.yaml
```

[결과]
```
026-02-06 02:51:14 [ℹ]  eksctl version 0.221.0
2026-02-06 02:51:14 [ℹ]  using region ap-northeast-2
2026-02-06 02:51:14 [✔]  using existing VPC (vpc-07151864d34430640) and subnets (private:map[ap-northeast-2a:{subnet-09b68fab9521791fb ap-northeast-2a 10.0.10.0/24 0 } ap-northeast-2b:{subnet-08c3050a617b30d0e ap-northeast-2b 10.0.11.0/24 0 }] public:map[])
2026-02-06 02:51:14 [!]  custom VPC/subnets will be used; if resulting cluster doesn't function as expected, make sure to review the configuration of VPC/subnets
2026-02-06 02:51:14 [ℹ]  nodegroup "ng-x86" will use "" [AmazonLinux2023/1.34]
2026-02-06 02:51:14 [!]  Auto Mode will be enabled by default in an upcoming release of eksctl. This means managed node groups and managed networking add-ons will no longer be created by default. To maintain current behavior, explicitly set 'autoModeConfig.enabled: false' in your cluster configuration. Learn more: https://eksctl.io/usage/auto-mode/
2026-02-06 02:51:14 [ℹ]  using Kubernetes version 1.34
2026-02-06 02:51:14 [ℹ]  creating EKS cluster "infer-on-eks" in "ap-northeast-2" region with managed nodes
2026-02-06 02:51:14 [ℹ]  1 nodegroups (ng-x86) were included (based on the include/exclude rules)
...
2026-02-06 03:11:52 [ℹ]  created namespace "karpenter"
2026-02-06 03:11:52 [ℹ]  created serviceaccount "karpenter/karpenter"
2026-02-06 03:11:52 [ℹ]  adding identity "arn:aws:iam::499514681453:role/eksctl-KarpenterNodeRole-infer-on-eks" to auth ConfigMap
2026-02-06 03:11:52 [ℹ]  adding Karpenter to cluster infer-on-eks
2026-02-06 03:12:12 [ℹ]  kubectl command should work with "/home/ec2-user/.kube/config", try 'kubectl get nodes'
2026-02-06 03:12:12 [✔]  EKS cluster "infer-on-eks" in "ap-northeast-2" region is ready
```

EKS 에서 클러스터 시큐리티 그룹은 컨트롤 플레인과 워커노드 사이의 통신을 가능하게 한다. 컨트롤 플레인은 10250 포트를 통해 노드의 큐블렛과 통신하고 워커노드는 443 포트를 이용하여 컨트롤 플레인의 API 서버에 접근을 시도한다. 아래 명령어는 클러스터 시큐리티 그룹에 "karpenter.sh/discovery=${CLUSTER_NAME}" 태그가 존재하는지 확인하는 스크립트이다. 카펜터가 노드를 생성할 때, 이와 동일한 태그를 가진 시큐리티 그룹을 찾아 신규 노드에 할당하게 된다. 시큐리티 그룹 검색에 실패하게 되는 경우, EC2 인스턴스는 생성되지만 EKS 클러스터에 조인하지 못한다.  
```
aws ec2 create-tags \
  --resources $(aws eks describe-cluster --name ${CLUSTER_NAME} --query \
					"cluster.resourcesVpcConfig.clusterSecurityGroupId" --output text) \
  --tags Key=karpenter.sh/discovery,Value=${CLUSTER_NAME}
```
참고로 이 태그는 Karpenter가 보안 그룹을 찾는 용도이고, Service 타입 LoadBalancer와는 관계가 없다. 쿠버네티스가 LoadBalancer Service용 로드 밸런서의 인바운드 규칙을 추가할 노드 보안 그룹은 `kubernetes.io/cluster/${CLUSTER_NAME}` 태그로 찾는데, EKS가 클러스터 보안 그룹에 이 태그를 이미 붙여 둔다(위 출력의 `kubernetes.io/cluster/infer-on-eks = owned`). 이 워크샵은 5장에서 AWS Load Balancer Controller로 ALB를 쓴다.  
```
aws ec2 describe-security-groups \
  --group-ids $(aws eks describe-cluster --name ${CLUSTER_NAME} --query \
					"cluster.resourcesVpcConfig.clusterSecurityGroupId" --output text) \
  --query "SecurityGroups[0].Tags" \
  --output table
```
[결과]
```
----------------------------------------------------------------------------------
|                             DescribeSecurityGroups                             |
+-------------------------------------+------------------------------------------+
|                 Key                 |                  Value                   |
+-------------------------------------+------------------------------------------+
|  kubernetes.io/cluster/infer-on-eks |  owned                                   |
|  karpenter.sh/discovery             |  infer-on-eks                            |
|  Name                               |  eks-cluster-sg-infer-on-eks-1219553790  |
|  aws:eks:cluster-name               |  infer-on-eks                            |
+-------------------------------------+------------------------------------------+
```

### 추가 정책 설정 (eksctl 0.234.0 이상이면 필요 없음) ###
예전 eksctl로 만든 클러스터에서는 Karpenter 1.8.1(EKS 1.34) 컨트롤러 역할에 아래 정책이 빠져 있어서, Karpenter가 프로비저닝한 노드가 클러스터에 조인되지 않았다(노드 describe 시 Not Ready 상태).
eksctl 0.234.0에서는 이 권한이 이미 들어 있어 패치 없이도 GPU 노드가 조인되는 것을 확인했다. 먼저 아래 명령으로 eksctl이 붙인 관리형 정책(eksctl-KarpenterControllerPolicy-<클러스터>)에 권한이 있는지 보고, 없을 때만 패치한다.

```
ROLE=eksctl-${CLUSTER_NAME}-iamservice-role
ARN=$(aws iam list-attached-role-policies --role-name ${ROLE} --query "AttachedPolicies[0].PolicyArn" --output text)
VER=$(aws iam get-policy --policy-arn ${ARN} --query Policy.DefaultVersionId --output text)
aws iam get-policy-version --policy-arn ${ARN} --version-id ${VER} --query PolicyVersion.Document --output json \
  | grep -oE '"(eks:DescribeCluster|iam:CreateInstanceProfile)"' | sort -u
```
두 액션이 모두 나오면 아래 패치는 건너뛴다.

* eksctl-infer-on-eks-iamservice-role 에 정책 추가(OIDC 정책 누락)
```
POLICY_JSON=$(cat <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "VisualEditor0",
            "Effect": "Allow",
            "Action": "eks:DescribeCluster",
            "Resource": "arn:aws:eks:${AWS_REGION}:${AWS_ACCOUNT_ID}:cluster/${CLUSTER_NAME}"
        },
        {
            "Effect": "Allow",
            "Action": [
                "iam:CreateInstanceProfile",
                "iam:DeleteInstanceProfile",
                "iam:GetInstanceProfile",
                "iam:TagInstanceProfile",
                "iam:AddRoleToInstanceProfile",
                "iam:RemoveRoleFromInstanceProfile",
                "iam:ListInstanceProfiles"
            ],
            "Resource": "*"
        }
    ]
}
EOF
)

aws iam put-role-policy \
    --role-name eksctl-${CLUSTER_NAME}-iamservice-role \
    --policy-name EKS_OIDC_Support_Policy \
    --policy-document "$POLICY_JSON"
```


## 클러스터 삭제 ##
#### 0. 카펜터 노드 정리 ####
카펜터가 만든 EC2 인스턴스가 남아 있으면 서브넷/VPC 삭제가 실패하므로, 노드 역할을 지우기 전에 노드풀을 먼저 삭제해 노드를 반납한다.
```
kubectl delete nodepool --all
kubectl get nodeclaims          # 모두 사라질 때까지 대기
kubectl delete ec2nodeclass --all
```
#### 1. 카펜터 인스턴스 프로파일 삭제 #### 
```
ROLE_NAME="eksctl-KarpenterNodeRole-${CLUSTER_NAME}"
for p in $(aws iam list-attached-role-policies --role-name "$ROLE_NAME" --query 'AttachedPolicies[*].PolicyArn' --output text); do aws iam detach-role-policy --role-name "$ROLE_NAME" --policy-arn "$p"; done
for p in $(aws iam list-role-policies --role-name "$ROLE_NAME" --query 'PolicyNames[*]' --output text); do aws iam delete-role-policy --role-name "$ROLE_NAME" --policy-name "$p"; done
for i in $(aws iam list-instance-profiles-for-role --role-name "$ROLE_NAME" --query 'InstanceProfiles[*].InstanceProfileName' --output text); do aws iam remove-role-from-instance-profile --instance-profile-name "$i" --role-name "$ROLE_NAME"; aws iam delete-instance-profile --instance-profile-name "$i"; done
aws iam delete-role --role-name "$ROLE_NAME"
```
#### 2. 클러스터 삭제 ####
```
eksctl delete cluster -f cluster.yaml
```





#### 3. S3 버킷과 IAM 정책 삭제 ####
C4에서 만든 모델 버킷과 S3 읽기 정책은 클러스터를 지워도 남는다. 남겨 두면 비용이 계속 나가고, 워크샵을 다시 진행할 때 `create-bucket`과 `create-policy`가 이미 있다는 오류로 실패한다.
IRSA 역할(`${CLUSTER_NAME}-gemma-s3-read`)은 `eksctl delete cluster`가 함께 지우므로, 클러스터를 삭제한 뒤에 실행한다.
```
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export BUCKET="${CLUSTER_NAME:?}-${AWS_ACCOUNT_ID:?}"

aws s3 rb "s3://${BUCKET}" --force       # 버킷 안의 객체까지 모두 삭제

POLICY_ARN="arn:aws:iam::${AWS_ACCOUNT_ID}:policy/${CLUSTER_NAME}-gemma-s3-read"
aws iam delete-policy --policy-arn "${POLICY_ARN}"
```
