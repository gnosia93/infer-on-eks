# infer-on-eks 테스트 가이드

이 저장소는 EKS 기반 LLM 추론 워크샵(레슨은 `lesson/`, 목차는 `readme.md`)이다.
이 파일(`.claude/CLAUDE.md`)과 `test-harness/`는 워크샵 본문이 아니라 ssh-gate 기반 반복 테스트용이다.

## 테스트 환경: ssh-gate

- 모든 aws, eksctl, kubectl, helm 명령은 로컬이 아니라 **ssh-gate EC2에서 실행**한다.
  - `ssh -o BatchMode=yes ssh-gate '<명령>'`
  - 접속 정보는 `~/.ssh/config`의 `Host ssh-gate`에 있다(ec2-user, Amazon Linux 2023).
- 리전은 `ap-northeast-2`이고, 계정은 ssh-gate의 기본 계정을 쓴다.
  - ssh-gate의 인스턴스 역할을 쓴다.
- 설치된 도구는 `~/bin/kubectl`(v1.33.3), `/usr/local/bin/eksctl`, helm v4다.
  - 비대화형 ssh에서는 `export PATH=$HOME/bin:$PATH`가 필요하다.
- 레슨 파일은 `rsync -az --exclude .git --exclude images ./ ssh-gate:~/infer-on-eks/`로 복사해서 사용한다.

## C1(VPC)은 건너뛴다

- `cf/inf-vpc.yaml` 스택은 만들지 않는다. VS Code 서버(`ioe-x86-code`)와 `GetStartedEKS_Role`도 만들지 않는다.
  - 레슨의 "VS Code 서버 터미널에서 실행" 단계는 모두 ssh-gate에서 실행한다.
- `cf/inf-vpc.yaml`은 워크샵용이므로 저장소에서 지우지 않는다.
- 대신 `test-harness/vpc-up.sh`로 같은 네트워크를 만든다.
  - VPC `Name=infer-on-eks`(10.0.0.0/16)
  - 서브넷 `IOE-pub-subnet-1/2`, `IOE-priv-subnet-1/2`
  - 서브넷 태그 `karpenter.sh/discovery`, `kubernetes.io/role/elb`, `kubernetes.io/role/internal-elb`
  - NAT Gateway, S3 게이트웨이 엔드포인트
  - 모든 리소스에 `Project=infer-on-eks` 태그를 붙인다.
- 실행:
  ```
  scp test-harness/vpc-*.sh ssh-gate:~/
  ssh ssh-gate './vpc-up.sh'      # 생성 (NAT 대기 포함 약 2~3분)
  ssh ssh-gate './vpc-down.sh'    # 삭제 (EKS 클러스터를 먼저 지운 뒤 실행)
  ```
- C2(`lesson/2-create-eks.md`)는 `Name=infer-on-eks` 태그로 VPC를 찾고 `IOE-priv-subnet-*`로 서브넷을 찾으므로 그대로 진행하면 된다.

## 정리 순서 (비용 주의)

GPU 노드와 NAT Gateway에서 비용이 발생하므로, 테스트를 마치거나 중단하면 반드시 정리한다.

0. 클러스터를 지우기 전에 AWS 리소스를 만드는 쿠버네티스 객체부터 지운다. 클러스터를 먼저 지우면 이 리소스가 남아 VPC 삭제가 실패한다.
   - C5 ALB: `kubectl delete ingress litellm -n llm-serving`으로 ALB를 지우고, 5-alb-ingress.md "정리"대로 LBC를 제거한다.
   - C11 Langfuse: `helm uninstall langfuse -n langfuse` 후 `kubectl delete namespace langfuse`로 PVC(EBS 볼륨)를 지운다. `kubectl get pv`가 비어야 한다.
1. `kubectl delete nodepool --all`을 실행하고, 노드 클레임이 모두 없어질 때까지 기다린다.
2. 2-create-eks.md "클러스터 삭제" 절차대로 Karpenter 노드 역할과 인스턴스 프로파일을 삭제한다.
3. `eksctl delete cluster -f cluster.yaml`을 실행한다.
4. C4 이후에 만든 S3 버킷과 IAM 정책을 삭제한다. 2-create-eks.md "클러스터 삭제" 3단계와 같다.
   - S3 버킷: `aws s3 rb s3://infer-on-eks-<계정ID> --force`
   - IAM 정책: `infer-on-eks-gemma-s3-read`, `AWSLoadBalancerControllerIAMPolicy`
     - LBC 정책은 IRSA 역할이 남아 있으면 DeleteConflict로 지워지지 않으므로, 클러스터 삭제가 끝난 뒤에 지운다.
   - 남겨 두면 다음 테스트에서 `create-bucket`과 `create-policy`가 실패한다.
5. `./vpc-down.sh`를 실행한다.
6. 남은 리소스가 없는지 확인한다.
   - EC2: `aws ec2 describe-instances --filters Name=tag:Project,Values=infer-on-eks`
   - EKS: `aws eks list-clusters`
   - CloudFormation 스택: `eksctl-*`
   - S3: `aws s3 ls | grep infer-on-eks`
   - IAM 정책: `aws iam list-policies --scope Local --query "Policies[?contains(PolicyName,'infer-on-eks')].PolicyName"`

## 작업 규칙

- 커밋 메시지, 코드 주석, 문서에 Claude나 AI 작성 표기(Co-Authored-By 등)를 넣지 않는다.
- 커밋은 로컬에 하고, push는 사용자가 요청할 때만 한다.
- 레슨 수정은 실제 테스트 결과를 근거로 한다. 미해결 항목은 `.claude/verify.md`를 참고한다.
- "확인할 수 없다", "근거가 없다"고 적기 전에 1차 출처를 직접 찾아본다.
  - 출처: 공식 문서, 릴리스 노트, GitHub 저장소와 API, Hugging Face API, 컨테이너·Helm·OCI 레지스트리, AWS Price List API, WebSearch/WebFetch
  - 그래도 확인되지 않아 verify.md에 남길 때는 어디서 무엇으로 찾아봤는지(URL, 명령, 검색어)를 함께 적는다.
  - 다른 에이전트가 "모르겠다"고 보고한 항목도 그대로 옮기지 말고 직접 확인한다.
- 테스트 중에는 비용보다 레슨 시나리오를 그대로 따르는 것을 우선한다. GPU 인스턴스 생성도 확인 없이 진행한다.
- 보안상 EC2 키페어는 절대로 만들거나 등록(`create-key-pair`, `import-key-pair`)하지 않는다. 꼭 필요하면 사용자에게 먼저 물어본다.
- 테스트를 시작하면 10분마다 진행 상황을 보고한다(`/loop 10m`으로 예약). 완료/진행 중/대기 단계와 발견한 레슨 문제를 표로 짧게 정리한다.
- 테스트가 끝나면 다음 순서로 마무리한다.
  1. 커밋을 `origin/main`에 push한다.
  2. 위 "정리 순서"대로 테스트 리소스(EKS 클러스터, VPC)를 삭제한다.
  3. 마지막으로 ssh-gate 인스턴스에서 인스턴스 역할을 detach한다. 역할을 떼면 aws 명령을 쓸 수 없으므로 반드시 마지막에 한다.
