# 워크샵용 EC2 IAM 역할 구성

이 워크샵의 `aws`, `eksctl`, `kubectl`, `helm` 명령을 **원격 EC2 인스턴스에서 실행**할 때, 그 EC2에 붙일 IAM 역할과 정책을 정리한 문서다.
레포의 모든 lesson 에 나오는 AWS CLI / eksctl 명령을 훑어서 필요한 권한을 뽑았고, eksctl 공식 [Minimum IAM policies](https://eksctl.io/usage/minimum-iam-policies/)를 기본으로 삼았다.

> **먼저 알아 둘 점**
> * 정책 JSON의 `<ACCOUNT_ID>` 는 본인 계정 ID(12자리)로 바꾼다.
> * 이 문서는 문서 검토로 만든 것이며 실제 계정에서 전 과정을 돌려 검증한 것은 아니다. 실행 중 `AccessDenied` 가 나오면 오류 메시지에 나온 액션을 마지막 정책(3.3)에 추가한다.
> * 전용 테스트 계정이라면 가장 간단한 방법은 `AdministratorAccess` 하나를 붙이는 것이다. 아래 구성은 그보다 범위를 좁힌 버전이다.

---

## 1. 어떤 명령이 어떤 권한을 쓰나

| lesson | 이 EC2에서 실행하는 명령 | 필요한 권한 |
| :--- | :--- | :--- |
| 1-create-vpc | `aws cloudformation create-stack` (VPC, NAT, 엔드포인트, code-server EC2, IAM 역할) | CloudFormation, EC2/VPC 전체, IAM(스택이 만드는 역할·정책·인스턴스 프로파일) |
| 2-create-eks | `eksctl create cluster` (Karpenter 포함), `aws ec2 create-tags`, `aws iam put-role-policy`, 삭제 시 `aws iam list-*/delete-*` | EKS, CloudFormation, EC2, Auto Scaling, IAM(eksctl-* 역할, OIDC), SQS·EventBridge(Karpenter 중단 큐), SSM 파라미터(AMI 조회), KMS |
| 3-gpu | `aws sqs get-queue-url`, `aws cloudformation describe-stack-resources` | SQS, CloudFormation |
| 4-vllm | `aws s3api create-bucket`, `aws s3 sync`, `aws iam create-policy`, `eksctl create iamserviceaccount` | S3, IAM(정책 생성, eksctl-* 역할) |
| 5-alb-ingress | `aws iam create-policy/delete-policy`, `eksctl create/delete iamserviceaccount`, `aws elbv2 describe-*` | IAM, ELB(읽기) |
| 6-optimize-s3 | 디렉터리 버킷(S3 Express One Zone) `create-bucket` | `s3express:*` (일반 `s3:*` 와 별개) |
| 6-optimize-nodepool | `aws ssm get-parameter`(Bottlerocket 버전), `aws ssm send-command/start-session`, `aws ec2 get-console-output` | SSM 파라미터·Run Command·Session Manager, EC2 |
| 8-cni / 4-network | `aws eks update-addon/describe-addon/list-insights` | EKS |
| 10-lws, SOCI 문서 | ECR 로 이미지 push (`docker buildx --push`, `nerdctl push`) | ECR push, 저장소 생성 |
| (선택) ec2-litellm, claude/* | Bedrock 호출, `aws ssm put-parameter`, AgentCore Gateway 생성 | Bedrock, SSM, AgentCore, IAM |

모든 lesson 의 `kubectl`, `helm` 명령은 IAM 권한이 아니라 **EKS 클러스터 접근 권한**으로 동작한다(5장 참고).

---

## 2. 붙일 정책 목록 (요약)

| # | 정책 이름 | 종류 | 용도 |
| :--- | :--- | :--- | :--- |
| 1 | `AmazonEC2FullAccess` | AWS 관리형 | EC2·VPC·보안 그룹·Launch Template, ELB, Auto Scaling, CloudWatch |
| 2 | `AWSCloudFormationFullAccess` | AWS 관리형 | VPC 스택, eksctl 이 만드는 스택 |
| 3 | `AmazonS3FullAccess` | AWS 관리형 | 모델 버킷 생성·업로드 |
| 4 | `AmazonEC2ContainerRegistryPowerUser` | AWS 관리형 | ECR 로그인, 이미지 push/pull |
| 5 | `AmazonSSMManagedInstanceCore` | AWS 관리형 | (선택) 이 EC2에 Session Manager로 접속할 때 |
| 6 | `EksAllAccess` | 고객 관리형 (직접 생성) | eksctl 공식 정책: EKS, AMI 파라미터, KMS |
| 7 | `IamLimitedAccess` | 고객 관리형 (직접 생성) | eksctl 공식 정책: eksctl-* 역할, OIDC, 서비스 연결 역할 |
| 8 | `InferOnEksWorkshopExtras` | 고객 관리형 (직접 생성) | 이 워크샵에만 필요한 추가 권한 (Karpenter 큐, S3 Express, SSM, ECR 저장소 생성, eksctl-* 밖의 IAM 이름) |
| 9 | `InferOnEksBedrockOptional` | 고객 관리형 (선택) | Bedrock 호출, AgentCore Gateway (claude/* 문서를 이 EC2에서 할 때만) |

* 역할 하나에 붙일 수 있는 관리형 정책은 기본 **10개**다. 위 구성은 최대 9개라 한도 안에 들어간다.
* `AmazonS3FullAccess` 는 `s3:*` 만 허용하고 `s3express:*` 는 포함하지 않는다. 그래서 디렉터리 버킷 권한은 8번에 넣었다.
* `AmazonEC2ContainerRegistryPowerUser` 에는 `ecr:CreateRepository` 가 없다. 그래서 8번에 넣었다.

---

## 3. 직접 만들 정책 JSON

IAM 콘솔 → **Policies → Create policy → JSON** 탭에 붙여 넣고, 표의 이름으로 저장한다.

### 3.1 EksAllAccess (eksctl 공식)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow", "Action": "eks:*", "Resource": "*" },
    {
      "Effect": "Allow",
      "Action": ["ssm:GetParameter", "ssm:GetParameters"],
      "Resource": [
        "arn:aws:ssm:*:<ACCOUNT_ID>:parameter/aws/*",
        "arn:aws:ssm:*::parameter/aws/*"
      ]
    },
    { "Effect": "Allow", "Action": ["kms:CreateGrant", "kms:DescribeKey"], "Resource": "*" },
    { "Effect": "Allow", "Action": ["logs:PutRetentionPolicy"], "Resource": "*" }
  ]
}
```

### 3.2 IamLimitedAccess (eksctl 공식)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile", "iam:GetInstanceProfile",
        "iam:RemoveRoleFromInstanceProfile", "iam:GetRole", "iam:CreateRole", "iam:DeleteRole",
        "iam:AttachRolePolicy", "iam:PutRolePolicy", "iam:UpdateAssumeRolePolicy",
        "iam:AddRoleToInstanceProfile", "iam:ListInstanceProfilesForRole", "iam:PassRole",
        "iam:DetachRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy",
        "iam:GetOpenIDConnectProvider", "iam:CreateOpenIDConnectProvider",
        "iam:DeleteOpenIDConnectProvider", "iam:TagOpenIDConnectProvider",
        "iam:ListAttachedRolePolicies", "iam:TagRole", "iam:UntagRole",
        "iam:GetPolicy", "iam:CreatePolicy", "iam:DeletePolicy", "iam:ListPolicyVersions"
      ],
      "Resource": [
        "arn:aws:iam::<ACCOUNT_ID>:instance-profile/eksctl-*",
        "arn:aws:iam::<ACCOUNT_ID>:role/eksctl-*",
        "arn:aws:iam::<ACCOUNT_ID>:policy/eksctl-*",
        "arn:aws:iam::<ACCOUNT_ID>:oidc-provider/*",
        "arn:aws:iam::<ACCOUNT_ID>:role/aws-service-role/eks-nodegroup.amazonaws.com/AWSServiceRoleForAmazonEKSNodegroup",
        "arn:aws:iam::<ACCOUNT_ID>:role/eksctl-managed-*"
      ]
    },
    {
      "Effect": "Allow",
      "Action": ["iam:GetRole", "iam:GetUser"],
      "Resource": [
        "arn:aws:iam::<ACCOUNT_ID>:role/*",
        "arn:aws:iam::<ACCOUNT_ID>:user/*"
      ]
    },
    {
      "Effect": "Allow",
      "Action": ["iam:CreateServiceLinkedRole"],
      "Resource": "*",
      "Condition": {
        "StringEquals": {
          "iam:AWSServiceName": ["eks.amazonaws.com", "eks-nodegroup.amazonaws.com", "eks-fargate.amazonaws.com"]
        }
      }
    }
  ]
}
```

### 3.3 InferOnEksWorkshopExtras (이 워크샵 전용)

eksctl 공식 정책은 IAM 리소스를 `eksctl-*` 이름으로 제한한다. 이 워크샵은 그 밖의 이름(`AWSLoadBalancerControllerIAMPolicy`, `infer-on-eks-*` 정책, Karpenter가 만든 인스턴스 프로파일, VPC 스택의 `GetStartedEKS_*`)도 다루기 때문에 아래를 추가한다.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "KarpenterInterruptionQueue",
      "Effect": "Allow",
      "Action": ["sqs:*", "events:*"],
      "Resource": "*"
    },
    {
      "Sid": "S3ExpressDirectoryBucket",
      "Effect": "Allow",
      "Action": ["s3express:*"],
      "Resource": "*"
    },
    {
      "Sid": "EcrCreateRepository",
      "Effect": "Allow",
      "Action": ["ecr:CreateRepository", "ecr:TagResource"],
      "Resource": "*"
    },
    {
      "Sid": "SsmRunCommandAndSession",
      "Effect": "Allow",
      "Action": [
        "ssm:SendCommand", "ssm:GetCommandInvocation", "ssm:ListCommandInvocations",
        "ssm:DescribeInstanceInformation",
        "ssm:StartSession", "ssm:TerminateSession", "ssm:ResumeSession"
      ],
      "Resource": "*"
    },
    {
      "Sid": "WorkshopIamPolicies",
      "Effect": "Allow",
      "Action": [
        "iam:CreatePolicy", "iam:DeletePolicy", "iam:GetPolicy", "iam:GetPolicyVersion",
        "iam:ListPolicyVersions", "iam:CreatePolicyVersion", "iam:DeletePolicyVersion", "iam:TagPolicy"
      ],
      "Resource": [
        "arn:aws:iam::<ACCOUNT_ID>:policy/AWSLoadBalancerControllerIAMPolicy",
        "arn:aws:iam::<ACCOUNT_ID>:policy/infer-on-eks-*"
      ]
    },
    {
      "Sid": "EksctlRoleListing",
      "Effect": "Allow",
      "Action": ["iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole"],
      "Resource": "arn:aws:iam::<ACCOUNT_ID>:role/eksctl-*"
    },
    {
      "Sid": "KarpenterInstanceProfileCleanup",
      "Effect": "Allow",
      "Action": ["iam:GetInstanceProfile", "iam:RemoveRoleFromInstanceProfile", "iam:DeleteInstanceProfile"],
      "Resource": "arn:aws:iam::<ACCOUNT_ID>:instance-profile/*"
    },
    {
      "Sid": "VpcStackIamOnlyIfLesson1RunsHere",
      "Effect": "Allow",
      "Action": [
        "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:TagRole", "iam:UntagRole",
        "iam:AttachRolePolicy", "iam:DetachRolePolicy", "iam:PassRole",
        "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile", "iam:GetInstanceProfile",
        "iam:AddRoleToInstanceProfile", "iam:RemoveRoleFromInstanceProfile"
      ],
      "Resource": [
        "arn:aws:iam::<ACCOUNT_ID>:role/GetStartedEKS_Role",
        "arn:aws:iam::<ACCOUNT_ID>:instance-profile/GetStartedEKS_Profile"
      ]
    }
  ]
}
```

| Sid | 왜 필요한가 |
| :--- | :--- |
| `KarpenterInterruptionQueue` | `cluster.yaml` 의 `withSpotInterruptionQueue: true` 로 eksctl 이 CloudFormation 으로 SQS 큐와 EventBridge 규칙을 만든다. CloudFormation 은 호출자 권한으로 리소스를 만든다. |
| `S3ExpressDirectoryBucket` | 6-optimize-s3 의 디렉터리 버킷 생성과 업로드 |
| `EcrCreateRepository` | push 할 ECR 저장소를 처음 만들 때 |
| `SsmRunCommandAndSession` | 6-optimize-nodepool 의 노드 진단. `start-session` 은 EC2에 [Session Manager 플러그인](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html) 설치도 필요하다. |
| `WorkshopIamPolicies` | 4-vllm 의 `${CLUSTER_NAME}-gemma-s3-read`, 5-alb 의 `AWSLoadBalancerControllerIAMPolicy` 생성·삭제 |
| `EksctlRoleListing` | 2-create-eks 삭제 절차의 `list-role-policies` (eksctl 공식 정책에 없음) |
| `KarpenterInstanceProfileCleanup` | Karpenter 가 만든 인스턴스 프로파일은 `eksctl-*` 이름이 아니다. 2-create-eks 삭제 절차에서 지운다. 이름 규칙을 확인했다면 `instance-profile/infer-on-eks_*` 처럼 좁혀도 된다. |
| `VpcStackIamOnlyIfLesson1RunsHere` | 1-create-vpc 스택을 **이 EC2에서** 만들 때만 필요하다. 스택의 IAM 정책(`infer-on-eks-BastionEKSAdminPolicy-*`)은 위 `WorkshopIamPolicies` 의 `infer-on-eks-*` 로 커버된다. 로컬 PC나 CloudShell 에서 만든다면 이 Statement 는 지워도 된다. |

### 3.4 InferOnEksBedrockOptional (선택)

`ec2-litellm.md`, `lesson/claude/*` 를 이 EC2에서 실습할 때만 붙인다.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "BedrockInvoke",
      "Effect": "Allow",
      "Action": [
        "bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream",
        "bedrock:ListFoundationModels", "bedrock:ListInferenceProfiles", "bedrock:GetInferenceProfile"
      ],
      "Resource": "*"
    },
    {
      "Sid": "LiteLLMMasterKeyParameter",
      "Effect": "Allow",
      "Action": ["ssm:PutParameter", "ssm:GetParameter"],
      "Resource": "arn:aws:ssm:*:<ACCOUNT_ID>:parameter/litellm/*"
    },
    {
      "Sid": "AgentCoreGatewaySetup",
      "Effect": "Allow",
      "Action": [
        "bedrock-agentcore:CreateGateway", "bedrock-agentcore:GetGateway", "bedrock-agentcore:ListGateways",
        "bedrock-agentcore:CreateGatewayTarget", "bedrock-agentcore:GetGatewayTarget", "bedrock-agentcore:ListGatewayTargets",
        "bedrock-agentcore:PutResourcePolicy", "bedrock-agentcore:GetResourcePolicy",
        "bedrock-agentcore:InvokeGateway"
      ],
      "Resource": "*"
    },
    {
      "Sid": "AgentCoreGatewayServiceRole",
      "Effect": "Allow",
      "Action": ["iam:CreateRole", "iam:GetRole", "iam:PutRolePolicy", "iam:PassRole"],
      "Resource": "arn:aws:iam::<ACCOUNT_ID>:role/agentcore-websearch-gateway-role"
    }
  ]
}
```

* AgentCore 액션 이름은 [서비스 권한 참조](https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazonbedrockagentcore.html)에서 확인했다.
* `agentcore-websearch.md` 는 원래 CloudShell 실행을 전제로 쓰였다. CloudShell 에서 한다면 이 정책의 AgentCore 부분은 필요 없다.

---

## 4. 콘솔에서 만드는 순서

1. **IAM → Policies → Create policy** 로 3.1 ~ 3.3 (필요하면 3.4) 정책을 만든다.
2. **IAM → Roles → Create role**
   * Trusted entity type: **AWS service**, Use case: **EC2**
     (신뢰 정책이 `ec2.amazonaws.com` 의 `sts:AssumeRole` 로 자동 설정된다)
   * Permissions: 2장 표의 정책을 검색해 체크한다.
   * Role name: 예) `infer-on-eks-workstation-role`
3. 콘솔에서 EC2 용 역할을 만들면 **같은 이름의 인스턴스 프로파일이 자동으로 생성**된다.
4. **EC2 → 인스턴스 선택 → Actions → Security → Modify IAM role** 에서 위 역할을 고르고 저장한다. 재부팅은 필요 없다.
5. EC2 에서 확인한다.
   ```
   aws sts get-caller-identity
   # "Arn": "arn:aws:sts::<ACCOUNT_ID>:assumed-role/infer-on-eks-workstation-role/i-xxxx" 이면 성공
   ```
   `~/.aws/credentials` 나 `AWS_ACCESS_KEY_ID` 환경변수가 있으면 그쪽이 우선하므로 지운다.

---

## 5. 주의할 점

| 항목 | 내용 |
| :--- | :--- |
| **클러스터 관리자 = 이 역할** | `eksctl create cluster` 를 실행한 IAM 역할이 EKS 클러스터 관리자 권한(access entry)을 자동으로 받는다. 나중에 EC2 역할을 다른 것으로 바꾸면 `kubectl` 이 `Unauthorized` 가 된다. 콘솔 사용자나 다른 역할에서도 클러스터를 보려면 `aws eks create-access-entry` + `associate-access-policy` 로 추가한다. |
| **1-create-vpc 의 MY_IP** | `curl https://checkip.amazonaws.com` 을 EC2 에서 실행하면 **EC2 의 공인 IP** 가 들어간다. 보안 그룹은 code-server(9090) 접속을 그 IP 에만 열게 되므로, 로컬 PC 브라우저로 접속하려면 PC 의 IP 를 직접 넣는다. |
| **VPC 스택이 역할을 하나 더 만듦** | 1-create-vpc 스택은 code-server EC2 와 그 EC2 용 역할(`GetStartedEKS_Role`)을 따로 만든다. 그 EC2 를 작업 머신으로 쓴다면 이 문서의 역할은 필요 없다. 자체 EC2 를 쓴다면 스택의 code-server EC2 는 쓰지 않아도 된다. |
| **SCP / 권한 경계** | 조직 SCP 나 permissions boundary 가 있으면 위 정책을 붙여도 거부될 수 있다. 계정 관리자에게 확인한다. |
| **GPU 쿼터** | GPU 인스턴스(G/P 계열) vCPU 쿼터는 IAM 과 별개다. Service Quotas 에서 미리 늘려 둔다. |
| **권한 범위** | `AmazonEC2FullAccess`, `sqs:*`, `events:*`, `eks:*` 는 범위가 넓다. 워크샵 전용 계정이나 실습이 끝나면 역할을 분리·삭제하는 것을 권장한다. |

### 참고 문서
* [eksctl Minimum IAM policies](https://eksctl.io/usage/minimum-iam-policies/)
* [IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)
* [AWS managed policy reference](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/policy-list.html)
* [Grant IAM users access to Kubernetes with EKS access entries](https://docs.aws.amazon.com/eks/latest/userguide/access-entries.html)
