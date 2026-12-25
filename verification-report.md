# infer-on-eks 콘텐츠 검증 보고서

- 검증일: 2026-12-25
- 대상: `readme.md`, `lesson/*.md`(55개), `cf/inf-vpc.yaml`, `src/DiT/*`
- 방법: 각 컴포넌트의 공식 매뉴얼, 업스트림 소스, Helm 차트 values, 모델 카드, 데이터시트를 직접 가져와 레슨 내용과 하나씩 대조했습니다.
  - 매뉴얼 비교는 4개 영역으로 나눠 진행했습니다.
  - 일부 항목은 레포 파일과 원본 소스를 직접 열어 재확인했습니다. 이 항목은 표에 **★**로 표시했습니다.
  - 이 환경에서는 웹 검색이 막혀 있어, 공식 URL을 직접 가져오는 방식으로만 확인했습니다.
- 표기
  - **오류**: 매뉴얼과 다르거나, 그대로 따라 하면 실패하거나, 사실이 틀린 경우
  - **경고**: 구버전, 부정확, 레슨 간 불일치, 보안 위험
  - **의심**: 확인할 수 있는 근거를 찾지 못한 경우

---

## 1. 요약

| 영역 | 파일 | 오류 | 경고 | 상태 |
|---|---|---|---|---|
| 인프라 | `cf/inf-vpc.yaml`, `1-create-vpc.md`, `2-create-eks.md` | 2 | 6 | 수정 필요 |
| GPU | `3-gpu.md` | 1 | 3 | 수정 필요 |
| GPU | `12-gpu-selection.md` | 2 | 1 | 수정 필요 |
| GPU | `a4-dra.md` | 4 | 1 | **전면 재작성 권장** |
| GPU | `a3-gpu-trouble.md` | 0 | 0 | 정확 |
| 네트워크 | `8-cni-network-policy.md` | 0 | 1 | 대체로 정확 |
| 네트워크 | `4-network-optimization.md` | 1 | 0 | 수정 필요 |
| vLLM | `4-vllm.md`, `4-vllm-latency.md`, `4-model-selection.md` | 0 | 1 | 정확 |
| 콜드스타트 | `6-optimize-vllm-launch.md` | 2 | 0 | 수정 필요 |
| 콜드스타트 | `6-optimize-*`, readme 콜드스타트 수치 | 0 | 2 | 측정 근거 없음 |
| 콜드스타트 | `eks_s3_fast_model_loading_full_guide.md` | 5 | 2 | 수정 필요 |
| 콜드스타트 | `llm-coldstart-soci-*.md` | 4 | 1 | 수정 필요 |
| 분산 추론 | `10-lws.md`, `10-ray.md` | 5 | 1 | 수정 필요 |
| 라우팅 | `5-litellm.md`, `5-istio.md`, `5-alb-ingress.md` | 0 | 3 | 대체로 정확 |
| LiteLLM | `a1-litellm*.md` | 0 | 2 | 대체로 정확 (버전 보안 이슈) |
| LiteLLM | `a8-litellm-proxy.md` | 3 | 3 | 수정 필요 |
| LiteLLM | `ec2-litellm.md`, `claude-litellm.md` | 2 | 2 | 수정 필요 |
| KEDA | `7-keda-*.md` | 0 | 3 | 대체로 정확 |
| 평가 | `9-promptfoo-security.md` | 0 | 1 | 정확 |
| 평가 | `promptfoo-llm-benchmark.md` | 1 | 3 | 수정 필요 |
| 가드레일 | `10-llm-guardrail.md` | 3 | 0 | 수정 필요 |
| 관측 | `11.llm-observability-llmops.md` | 2 | 0 | 수정 필요 |
| 관측 | `11.gpu-monitoring.md` | 0 | 2 | 정확 |
| 관측 | `a2-efa-observability.md` | 3 | 0 | **메트릭 전면 수정 필요** |
| 사이징 | `model-gpu-sizing.md`, `gpu-llm-throughput-calculation-guide.md` | 4 | 1 | **결론(비용 절감률) 재계산 필요** |
| 기타 | RAG / Diffusion (`rag_considerations-v6.md`, `a5`, `a6`, `a7`) | 0 | 0 | 정확 |
| 코드 | `src/DiT` | 0 | 3 | 기능 버그 없음 |

**가장 영향이 큰 항목**
1. **GPU 사이징과 TCO 결론이 성립하지 않습니다.**
   - RTX PRO 6000의 대역폭이 1,800 GB/s로 적혀 있지만 실제는 1,597 GB/s입니다.
   - 인스턴스당 처리량 가정이 2,000 tok/s로, 이론 최대치(~1,298 tok/s)를 넘습니다.
   - 이를 바로잡으면 필요한 인스턴스가 20대에서 34대로 늘고, 절감률은 45%에서 약 7%로 떨어집니다.
2. **`a4-dra.md`는 현재 Kubernetes/EKS에서 동작하지 않습니다.** API 버전, Helm 값, 매니페스트 구조가 모두 다릅니다.
3. **`a2-efa-observability.md`의 EFA 메트릭 이름이 전부 틀렸습니다.** 쿼리, 대시보드, 알람이 모두 데이터를 반환하지 않습니다.
4. **LiteLLM 고정 버전에 Critical 보안 권고가 있습니다.**
   - 해당 버전: v1.108.15, v1.108.16, "v1.109.0 이상"
   - 대응: 1.108.33(LTS) 이상 또는 1.112.9 이상으로 올려야 합니다.
5. **URL이나 키가 잘린 곳이 여러 군데 있습니다.**
   - 예: `https://amazonaws.com:`, `://coreos.com`, `https://github.io`, `https://jetstack.io`
   - 복사/붙여넣기 과정에서 링크가 깨진 것으로 보입니다. IRSA와 ServiceMonitor가 바로 실패합니다.

---

## 2. 확인된 오류 (레슨 vs 공식 매뉴얼)

### 2.1 인프라 / GPU

| # | 위치 | 레슨 내용 | 매뉴얼 / 사실 | 출처 | 수정 제안 |
|---|---|---|---|---|---|
| 1 | `a4-dra.md:7` | EKS v1.33부터 DRA가 기본 활성화됨 | NVIDIA DRA 드라이버는 **EKS 1.34 이상**이 필요함 | [EKS NVIDIA DRA](https://docs.aws.amazon.com/eks/latest/userguide/device-management-nvidia-dra-device-plugin.html) | "EKS 1.34+ (resource.k8s.io/v1 GA)" |
| 2 | `a4-dra.md:16-20` | `gpu-operator --set dra.enabled=true --set driver.enabled=true` | GPU Operator에는 `dra.enabled` 값이 없음. EKS AMI에 드라이버가 이미 들어 있으므로 `driver.enabled=false`가 맞음. `helm repo add`도 빠져 있음 | [GPU Operator DRA](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/dra-intro-install.html), EKS 문서 | AWS 문서의 `dra-driver-nvidia-gpu` 차트 사용 |
| 3 | `a4-dra.md:29-41` | `resource.k8s.io/v1alpha3`, 평탄한 `deviceClassName/selectors`, `cel: "device.attributes['://nvidia.com'] >= 16384"` | v1에서는 `exactly:` 안에 넣어야 함. CEL은 `cel: {expression: ...}` 형식임. 메모리는 `device.capacity['gpu.nvidia.com'].memory.compareTo(quantity('16Gi')) >= 0`처럼 써야 함 | [K8s DRA](https://kubernetes.io/docs/concepts/scheduling-eviction/dynamic-resource-allocation/) | v1 스펙으로 재작성 |
| 4 | `a4-dra.md:57-64` | 컨테이너가 `volumeDevices`로 클레임을 연결하고, `resourceClaims[].source.resourceClaimTemplateName` 사용 | 컨테이너는 `resources.claims: [{name: ...}]`로 연결해야 함. `source` 필드는 1.31에서 제거됨. GPU 톨러레이션과 `gpu-test` 네임스페이스 생성도 빠져 있음 | EKS DRA 문서 | 위와 같음 |
| 5 | `12-gpu-selection.md:9` | RTX PRO 6000이 "FA-2 / FA-3 및 FP4 지원". A100은 "FA-3 비효율" | FlashAttention-3는 **Hopper(H100/H800) 전용**임. A100, Ada, Blackwell 워크스테이션 GPU(sm_120)에서는 실행되지 않음 | [flash-attention README](https://github.com/Dao-AILab/flash-attention) | "FA-2 (FA-3 미지원)" |
| 6 | `12-gpu-selection.md:10` | A100 40GB는 HBM2e | 40GB 모델은 **HBM2**이고, HBM2e는 80GB 모델임. 1,555 GB/s 수치는 맞음 | [A100 데이터시트](https://www.nvidia.com/content/dam/en-zz/Solutions/Data-Center/a100/pdf/nvidia-a100-datasheet-us-nvidia-1758950-r4-web.pdf) | HBM2로 수정 |
| 7 ★ | `3-gpu.md:158-167` | 예시 `nvidia-smi` 출력에 `NVIDIA T4G`, 드라이버 570.195.03, CUDA 13.0이 나옴 | T4G는 g5g(Graviton, arm64)에만 있는데, NodePool은 amd64로 설정됨. CUDA 13.x는 드라이버 R580 이상이 필요함 | [EC2 가속 인스턴스](https://docs.aws.amazon.com/ec2/latest/instancetypes/ac.html), [CUDA Release Notes](https://docs.nvidia.com/cuda/cuda-toolkit-release-notes/index.html) | 실제 amd64 노드의 출력으로 교체 |
| 8 ★ | `2-create-eks.md:3` vs `cf/inf-vpc.yaml:375` | VS Code 비밀번호가 `code!@#c` | UserData가 실제로 설정하는 값은 `inf!@#c`임. 서버 이름도 `com_x86_vscode`로 적혀 있지만 실제 태그는 `ioe-x86-code`임 | 레포 파일 | 둘 중 하나로 통일 |
| 9 | `cf/inf-vpc.yaml:363` | `IamInstanceProfile: GetStartedEKS_Profile` (문자열) | `!Ref`가 아니므로 CloudFormation이 의존성을 인식하지 못함. 프로파일이 생성되기 전에 인스턴스가 만들어져 실패할 수 있음 *(추론, likely)* | CFN 동작 원리 | `!Ref EKSCreatorProfile` |
| 10 | `4-network-optimization.md:12-14` | O(1) 성능을 위해 IPVS 전환을 권장 | IPVS 모드는 v1.35에서 **deprecated**됐고 1.43에서 제거됨. 공식 권장은 `nftables`임. NCCL TP/PP 트래픽은 Service VIP를 거치지 않으므로 kube-proxy와 무관함 | [K8s virtual IPs](https://kubernetes.io/docs/reference/networking/virtual-ips/) | nftables 권장으로 수정 |

### 2.2 vLLM / 콜드스타트 / 분산 추론

| # | 위치 | 레슨 내용 | 매뉴얼 / 사실 | 출처 | 수정 제안 |
|---|---|---|---|---|---|
| 11 | `eks_s3_fast_model_loading_full_guide.md:246` | `RUNAI_STREAMER_CHUNK_SIZE_BYTES` | 실제 이름은 `RUNAI_STREAMER_CHUNK_BYTESIZE`임. 잘못된 이름은 오류 없이 무시됨. `4-vllm.md:217`은 올바름 | [Run:ai env-vars](https://github.com/run-ai/runai-model-streamer/blob/master/docs/src/env-vars.md) | 변수명 수정 |
| 12 | 위 가이드 `:162`, `:300` | 버킷명 `--apne2-az1--x-s3` | 서울 리전의 S3 Express One Zone은 **apne2-az3만 지원**함. `6-optimize-s3.md`는 올바름 | [S3 Express AZ 표](https://docs.aws.amazon.com/AmazonS3/latest/userguide/endpoint-directory-buckets-AZ.html) | az3로 수정 |
| 13 | 위 가이드 `:359-361` | EC2NodeClass에 `amiFamily: AL2023`만 있고 `amiSelectorTerms`가 없음 | Karpenter v1에서 `amiSelectorTerms`는 **필수**임 | [Karpenter NodeClass](https://github.com/aws/karpenter-provider-aws/blob/v1.8.1/website/content/en/v1.8/concepts/nodeclasses.md) | `amiSelectorTerms: [{alias: al2023@latest}]` |
| 14 | 위 가이드 `:330-331` | taint `nvidia.com/gpu=true:NoSchedule` | nvdp 차트의 NFD worker는 `value: present`만 허용함. NFD 레이블이 붙지 않아 device plugin이 배치되지 않음 ★ | [nvdp values v0.20.2](https://github.com/NVIDIA/k8s-device-plugin/blob/v0.20.2/deployments/helm/nvidia-device-plugin/values.yaml) (144-152행) | `present`로 변경 |
| 15 | 위 가이드 `:41,49,58,199,239` | Llama-3-70B를 g5.2xlarge(A10G 24GB) 1장에 TP=1로 배포 | BF16 가중치만 약 140GB라 올라가지 않음. 같은 가이드의 표에 적힌 "20GB 이하" 조건과도 모순됨 | EC2 스펙 | 모델 또는 인스턴스 변경 |
| 16 | `10-lws.md:65` | `--device cpu` | vLLM v0.33.0에는 `--device` CLI 인자가 없어 "unrecognized arguments"로 종료됨 | vLLM `arg_utils.py` / `DeviceConfig` | 플래그 삭제 |
| 17 | `10-lws.md:132` | "vLLM은 CPU 휠을 PyPI에 안 올려서 직접 빌드" | Arm용 CPU 휠은 0.11.2부터 배포됨. 공식 이미지 `vllm/vllm-openai-cpu`도 있음 | vLLM CPU 설치 문서 | 문구 수정 |
| 18 | `10-lws.md:5-6` | 최신 릴리스 예시로 v0.7.0 | 현재 최신은 **v1.1.0**임 | [LWS tags](https://github.com/kubernetes-sigs/lws/tags) | 버전 갱신 |
| 19 | `10-ray.md:4-13` | vLLM 자체 분산은 '한 대의 컴퓨터'까지만 가능함 | Ray 없이 multiprocessing으로도 멀티노드 배포가 가능함(`--nnodes`, `--node-rank`, `--master-addr`) | vLLM `parallelism_scaling.md` | 문구 수정 |
| 20 | `10-ray.md:23,39-48` | NCCL은 "Ray가 열어준 통로". GCS가 객체 위치를 관리하고 객체는 "GPU 메모리"에 있음 | NCCL은 vLLM과 torch.distributed가 구성함. 객체 위치 메타데이터는 **owner 워커**가 관리함. object store는 노드별 **호스트 공유 메모리**임. GCS는 Global Control *Service*의 약자임 | [Ray objects](https://docs.ray.io/en/latest/ray-core/objects.html), [Ray fault tolerance](https://docs.ray.io/en/latest/ray-core/fault_tolerance/objects.html) | 설명 수정 |
| 21 | `llm-coldstart-soci-blog-outline.md:56-59`, `llm-coldstart-soci-karpenter-v2.md:105-108` | `soci create` + `soci push`(Index v1). 다이제스트가 변하지 않음 | SOCI snapshotter v0.10.0부터 Index v1을 기본으로 사용하지 않음. `soci convert`(v2)를 써야 하고, convert는 새 이미지(새 다이제스트)를 만듦 | [SOCI Index v2](https://github.com/awslabs/soci-snapshotter/blob/main/docs/soci-index-manifest-v2.md) | `soci convert`로 수정 |
| 22 | 위 두 파일 `:69-76`, `:115-124` | containerd 설정이 `plugins."io.containerd.grpc.v1.cri".containerd` | 이는 containerd 1.x 경로임. AL2023의 containerd 2.x에서는 `plugins.'io.containerd.cri.v1.images'`를 사용함 | [Karpenter Blueprint SOCI](https://aws-samples.github.io/karpenter-blueprints/blueprints/soci-snapshotter/) | 경로 갱신 |
| 23 | `llm-coldstart-soci-karpenter-v2.md:52-80` | balloon(placeholder) Deployment에 GPU 톨러레이션이 없음 | 레포의 GPU NodePool은 모두 `nvidia.com/gpu` 테인트를 가지고 있어 파드가 계속 Pending 상태로 남음 | `3-gpu.md:68` | 톨러레이션 추가 |
| 24 | `llm-coldstart-soci-karpenter-v2.md:137-142` | 3m40s→22s, 7m10s→1m25s, 18.5GB를 실측 결과처럼 제시 | outline 문서에서는 같은 숫자를 "기입하세요"라는 placeholder로 썼음. 레포의 실측값(이미지 9.7GB, 노드 65초, 풀 176초)과도 다름 | `4-vllm.md:394-398` | 실측값으로 교체하거나 "예시"로 명시 |
| 25 | `6-optimize-vllm-launch.md:48` | 컴파일 50초 + 캡처 14초 → "73초 단축, 120초" | 50 + 14 = 64초이므로 결과는 약 129초가 되어야 함. 73초의 근거가 없음 | 계산 | 숫자 수정 |
| 26 | `6-optimize-vllm-launch.md:43-45` | 볼륨 이름 `vllm-cache` | 기본 Deployment의 볼륨 이름은 `cache`임(`4-vllm.md:270,277`). 그대로 합치면 파드 생성이 거부됨 | 레포 파일 | 이름 통일 |

### 2.3 라우팅 / LiteLLM / KEDA

| # | 위치 | 레슨 내용 | 매뉴얼 / 사실 | 출처 | 수정 제안 |
|---|---|---|---|---|---|
| 27 ★ | `a8-litellm-proxy.md:69` | 어노테이션 키 `https://amazonaws.com:` | IRSA 키는 `eks.amazonaws.com/role-arn`임. 이대로면 Bedrock 호출이 전부 자격 증명 오류로 실패함. `5-alb-ingress.md:95`는 올바름 | EKS IRSA | 키 수정 |
| 28 | `a8-litellm-proxy.md:111-124,174` | ALB Gateway HTTPRoute가 ClusterIP Service를 대상으로 하고 TargetGroupConfiguration이 없음 | 기본 targetType은 `instance`이고, instance 모드는 nodePort를 타깃으로 등록함. ClusterIP에는 nodePort가 없어 등록이 실패할 것으로 보임 *(likely)* | [LBC TargetGroupConfiguration](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/gateway/targetgroupconfig/) | `targetType: ip` 추가 |
| 29 | `a8-litellm-proxy.md:21,218-223` | Gateway에 `alb.ingress.kubernetes.io/inbound-cidrs`를 붙여 무중단으로 변경 | Gateway API에서 IP 허용 목록은 `LoadBalancerConfiguration.spec.sourceRanges`로 설정함. 본문 매니페스트에는 화이트리스트 설정이 실제로 없음 | [LBC LoadBalancerConfiguration](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/gateway/loadbalancerconfig/) | `sourceRanges` 사용 |
| 30 ★ | `ec2-litellm.md:88-106`, `claude-litellm.md:50` | `ssh llm-proxy`로 셸 접속과 터널을 함께 열고, `claude()` 함수도 `ssh -fN llm-proxy` 실행 | `LocalForward 4000`은 `lite-llm` 호스트에만 있음. `llm-proxy`로는 터널이 열리지 않음 | 레포 파일 | `lite-llm`을 사용하거나 `llm-proxy`에 LocalForward 추가 |
| 31 ★ | `claude-litellm.md:11` | 키 헬퍼가 로컬의 `$HOME/.litellm.env`를 읽음 | 이 파일을 만드는 단계가 없음. 키는 EC2의 `~/litellm/.env`에 있으므로 빈 키가 전송되어 401이 남 | 레포 파일 | 키 복사 단계나 SSM 조회 단계 추가 |

### 2.4 평가 / 가드레일 / 관측 / 사이징

| # | 위치 | 레슨 내용 | 매뉴얼 / 사실 | 출처 | 수정 제안 |
|---|---|---|---|---|---|
| 32 ★ | `gpu-llm-throughput-calculation-guide.md:71,89-91,102-107` | RTX PRO 6000(g7e) 대역폭 **1,800 GB/s** | 공식 스펙은 **1,597 GB/s**임. 재계산 결과: 유효 대역폭 1,277.6 GB/s, 사용자당 약 20.3 tok/s(레슨 22.8), GPU당 약 1,298 tok/s(레슨 1,462), batch=1에서 약 40.6 tok/s(레슨 45-50) | [AWS g7e](https://aws.amazon.com/ec2/instance-types/g7e/), [NVIDIA RTX PRO 6000 Server](https://www.nvidia.com/en-us/data-center/rtx-pro-6000-blackwell-server-edition/) | 수치 재계산 |
| 33 | `model-gpu-sizing.md:31,34-36` | 인스턴스당 2,000 tok/s × 20대 = 40,000 | 요구량 40,500에 못 미침. 이론 최대치(~1,298)도 넘고, 같은 레포의 다른 계산(1,200 tok/s → 34대)과도 모순됨. 34대로 계산하면 월 약 $64,900이고 절감률은 **45% → 약 7%**임 | 계산, 위 출처 | readme 등에 적힌 "월 4,420만 원 / 연 5.3억 절감" 재검토 |
| 34 | `model-gpu-sizing.md:34-36` | "베드락 (상용 경량) GPT-4o-mini / Gemini Flash" | 두 모델 모두 Bedrock에 없음. $69,750은 OpenAI GPT-4o-mini 단가로 계산한 값이고, GPT-4o-mini는 현재 Deprecated임. Gemini 2.5 Flash 단가로는 약 $276,000임 | [Bedrock pricing](https://aws.amazon.com/bedrock/pricing/), [OpenAI gpt-4o-mini](https://developers.openai.com/api/docs/models/gpt-4o-mini) | 라벨과 비교 기준 수정 |
| 35 | `model-gpu-sizing.md:36` | Bedrock Gemma 4 31B 비용 $57,960 (서울 기준) | $57,960은 GovCloud 단가로 계산한 값임. US 리전 단가로는 $48,300이고, 서울 리전은 Gemma를 제공하지 않음 | [Bedrock pricing](https://aws.amazon.com/bedrock/pricing/) | 리전 표기와 금액 수정 |
| 36 ★ | `model-gpu-sizing.md:16` | "Gemma 4 9B" | 이런 모델은 **존재하지 않음**. Gemma 4 라인업은 E2B, E4B, 12B, 26B-A4B, 31B임 | Hugging Face google org | 12B 또는 E4B로 수정 |
| 37 | `promptfoo-llm-benchmark.md:107-112` | `bedrock:google.gemma-4-31b-it-v1:0`, `max_gen_len` | Gemma 4는 Mantle 경로(`bedrock:mantle:google.gemma-4-31b`)로만 호출됨. `max_gen_len`은 Llama 전용 파라미터이고, 이 경로에서는 `max_tokens`를 사용함 | [promptfoo Bedrock](https://www.promptfoo.dev/docs/providers/aws-bedrock/) | provider ID와 파라미터 수정 |
| 38 | `10-llm-guardrail.md:49-55,19` | `guardrail: litellm_proxy/llama_guard`, `model_name`. "NeMo는 LiteLLM 기본 통합" | LiteLLM의 `SupportedGuardrailIntegrations`에는 llama_guard도 NeMo도 없음 | [LiteLLM guardrails](https://docs.litellm.ai/docs/proxy/guardrails/quick_start), `litellm/types/guardrails.py` | `llm_as_a_judge`, `generic_guardrail_api`, custom guardrail 중 하나 사용 |
| 39 | `10-llm-guardrail.md:10-11` | Llama Guard 3가 한국어를 지원하는 "메타의 최신" 모델 | 모델 카드의 지원 언어에 한국어가 없음. 최신 버전은 Llama Guard 4(2025-04)임. WildGuard도 영어 전용임 | [Llama-Guard-3-1B](https://huggingface.co/meta-llama/Llama-Guard-3-1B) | 문구 수정 |
| 40 | `10-llm-guardrail.md:82-98` | `CrossEncoder.predict` 결과에 `scores[0][0] > 0.8` 적용 | 레이블이 여러 개인 모델은 확률이 아니라 **raw logit**을 반환함. 사용한 모델도 영어 전용(SNLI/MNLI)임 | sentence-transformers 소스 | `apply_softmax=True` 사용, 다국어 모델 검토 |
| 41 | `a2-efa-observability.md:70-220` | `node_net_efa_*`, `tx_dropped`, `rx_errors` 등 | 실제 메트릭은 `node_amazonefa_*`(`rx_drops`, `retrans_*` 등)임. 쿼리, 대시보드, 알람이 모두 빈 결과를 반환함 | [awsome-distributed-training](https://github.com/aws-samples/awsome-distributed-training) `observability/efa-node-exporter` | 메트릭 이름 전면 수정 |
| 42 | `a2-efa-observability.md:35,43` | hostNetwork, 포트 9100 | kube-prometheus-stack의 node-exporter와 포트가 충돌함. 업스트림 차트는 8100을 사용함 | 위 저장소 EKS 차트 | 8100으로 변경 |
| 43 ★ | `a2-efa-observability.md:179,228`, `11.llm-observability-llmops.md:13,19,94,158,177` | `apiVersion: ://coreos.com`, `https://slack.com`, `https://jetstack.io`, `https://github.io` 등 | URL과 API 그룹이 잘려 있음. 올바른 값은 `monitoring.coreos.com/v1`, `https://charts.jetstack.io`, `https://langfuse.github.io/langfuse-k8s` 등임 | [langfuse-k8s](https://github.com/langfuse/langfuse-k8s) | 원래 URL로 복구 |
| 44 | `11.llm-observability-llmops.md:99-155` | Langfuse values에 Altinity Operator, MinIO, `existingSecretKey`, Bitnami Postgres | 차트 v2부터 구성이 바뀜. ClickHouse는 공식 operator, 오브젝트 스토리지는 SeaweedFS, Redis는 Valkey(키 이름 `existingSecretPasswordKey`), Postgres는 groundhog2k 차트를 사용함 | langfuse-k8s `values.yaml` | values 갱신 |

---

## 3. 경고 (구버전, 부정확, 불일치, 보안)

| 위치 | 내용 | 근거 |
|---|---|---|
| `3-gpu.md:69-71` ★ | 결론("present가 아니면 동작하지 않음")은 맞지만 원인 설명이 틀림. device plugin 데몬은 `Exists`로 모든 값을 허용함. `present`만 허용하는 것은 **NFD worker**임. device plugin은 테인트를 추가하지 않고, 레이블은 GFD와 NFD가 붙임 | nvdp values v0.20.2 93-100행, 144-152행 |
| `3-gpu.md:246,250` | nccl-tests 이미지는 NVIDIA가 아니라 AWS가 배포함. EFA 장치는 VPC CNI가 아니라 EFA device plugin이 광고함 | EFA 문서 |
| `2-create-eks.md:63`, `3-gpu.md:7` | K8s 1.34는 2026-12-02에 표준 지원이 끝나 추가 비용이 드는 연장 지원 단계임. 1.35로 올리려면 Karpenter 1.9 이상이 필요함 | [EKS versions](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html), [Karpenter compat](https://karpenter.sh/docs/upgrading/compatibility/) |
| `2-create-eks.md:249-259` | Karpenter 노드 역할을 NodePool과 노드보다 먼저 삭제해 인스턴스가 고아로 남음 | 운영 순서 |
| `2-create-eks.md:185,208` | CLB 관련 태그 설명이 부정확함(`karpenter.sh/discovery`는 CLB와 무관). 오타 "EKS 1.3.4" | — |
| `cf/inf-vpc.yaml` | SSH가 0.0.0.0/0으로 열려 있음. IAM 정책에 삭제 계열 권한과 `iam:CreateServiceLinkedRole`이 없음. `sleep 5` 경쟁 조건이 있음 | — |
| `1-create-vpc.md:18` | `sed -i ""`는 macOS 전용이라 Linux에서 실패함 | — |
| `8-cni-network-policy.md:102` | "Deployment 없이 만든 파드는 불안정"은 부정확함. 실제 제약은 파드 이름 prefix가 고유해야 한다는 것임 | [VPC CNI NP](https://docs.aws.amazon.com/eks/latest/userguide/cni-network-policy.html) |
| `a4-dra.md:69` | Karpenter는 1.15부터 DRA를 지원하므로 "미성숙"이라는 이유는 구버전 기준임 | EKS DRA 문서 |
| readme, `6-optimize-*` | readme의 "7분 → 4분(-3초 / -2분 / -1분)"을 뒷받침하는 측정값이 레슨에 없음. `6-optimize-nodepool` 결과 열은 "측정값"으로 비어 있고, `6-optimize-cold-start.md:21`에는 "??"가 남아 있음 | 레포 파일 |
| `6-optimize-s3.md` | Run:ai Model Streamer가 S3 Express(directory bucket)를 지원하는지는 문서와 소스에서 확인되지 않음. 실측 검증이 필요함 | Run:ai 소스 |
| `eks_s3_*` | "반드시 동일 AZ" 설명이 `6-optimize-s3`과 모순됨(교차 AZ도 가능하지만 느림). AZ 이름 대신 AZ ID로 지정해야 함 | — |
| `6-optimize-cold-start.md:5` | "GPU 사용률이 항상 100% 근처"는 과장임 | — |
| LiteLLM 버전 (`5-litellm.md:150`, `a1-litellm.md:216`, `a1-litellm-phased-mig.md:36`) | v1.108.15, v1.108.16, "v1.109.0 이상"에 **Critical** 보안 권고가 있음(GHSA-pr9m-xfj5-j534, GHSA-6g5v-v6mm-qqfv). 최신 LTS 패치는 v1.108.35임 | GitHub Security Advisories |
| `5-litellm.md:13,24` | `forward_client_headers_to_llm_api`가 `x-*` 헤더만 전달한다는 설명은 부정확함(`anthropic-beta`, `x-pass-*`도 전달됨, 결론은 유지). session ID 정규식은 `.`과 `:`를 허용하지 않음 | [forward headers](https://docs.litellm.ai/docs/proxy/forward_client_headers) |
| `a1-litellm-phased-mig.md:249` | 파라미터 삭제 시 null 대신 `litellm_params_to_remove`를 사용하는 것이 문서화된 방법임 | [model management](https://docs.litellm.ai/docs/proxy/model_management) |
| `a8-litellm-proxy.md` | `v1beta1`은 구버전(`v1` 권장). HTTPRoute가 중복 정의됨. 마스터 키가 하드코딩됨. 인터넷에 HTTP로 노출됨. `main-latest` 태그 사용. 메인 트랙과 네이밍이 다름 | LBC 문서 |
| `claude-litellm.md:19-22` | "백업 후 병합"이라고 해 놓고 실제 명령은 덮어씀. 기존 파일이 없으면 `mv`에서 오류가 남 | — |
| `ec2-litellm.md:46` | IAM 사전 조건에 SSM만 있고 `bedrock:InvokeModel*`이 빠짐 | — |
| `7-keda-prometheus.md:18` | Grafana 기본 비밀번호 `prom-operator`는 구버전 정보임. 현재 차트(93.9.0)는 랜덤 비밀번호를 생성함 | kps 93.9.0 values |
| `7-keda-*` | 존재하지 않는 "9절"을 참조함. 콜드스타트를 "약 8분"이라고 했지만 계산상 7.2분임. 부하 파드에 `vllm-client` 레이블이 없어 NetworkPolicy 적용 후 차단됨 | 레포 파일 |
| `9-promptfoo-security.md:4` | 최신 버전은 0.128.0이고 Node 요구 사항이 바뀜(`^22.22.2 \|\| ^24.15.0 \|\| >=26`) | promptfoo package.json |
| `promptfoo-llm-benchmark.md` | `${VAR}` 대신 `{{ env.VAR }}` 문법을 써야 함. latency 10초 assert는 약 20 tok/s에서 달성할 수 없음. `gemini-2.5-flash`는 리다이렉트됨 | promptfoo 문서 |
| `gpu-llm-throughput-calculation-guide.md:79` | KV "0.25 MB/token"은 Gemma 4 31B의 하이브리드 어텐션(SWA + global)을 반영하지 않음. BF16 기준 약 0.86-0.9 MB/token이고, FP8 KV와 SWA를 반영해야 0.5 GB/user가 성립함 | HF config.json |
| `11.gpu-monitoring.md:45,413` | `--gpu-memory-utilization`은 KV 캐시 전용이 아니라 전체 GPU 메모리 예산임. Karpenter 1.15 이상의 DCGM 기반 노드 복구 설명이 단순화됨 | Karpenter disruption |
| readme | AWS에서는 InfiniBand/RoCE 대신 **EFA**를 사용함. C14 링크는 다른 저장소(`lgraph-agentic-ai` → `eks-agentic-ai`로 리다이렉트)를 가리킴. GPT-4o-mini는 Deprecated임 | — |
| `src/DiT` | 쿠키 인증 도입 시 CSRF 방어 필요. DB insert 실패 시 S3 객체가 고아로 남음. 잘못된 pubsub 메시지 하나로 스트림이 종료됨. `index.html`의 `required` 속성이 이미지만 보내는 img2img를 막음 | 코드 리뷰 |

---

## 4. 의심 / 확인 불가

| 위치 | 내용 |
|---|---|
| `4-vllm.md:196` | "Gemma 4 12B는 vLLM 0.23.0 이상 필요"의 출처를 찾지 못함 |
| `10-lws.md` | Ray 기반 멀티노드 CPU 파이프라인 병렬은 vLLM CPU 문서에 나오지 않음 |
| `a1-litellm*.md` | 악성 릴리스 "1.82.7, 1.82.8, 1.107.0" 관련 공식 권고문을 찾지 못함(PyPI에서 삭제된 것은 확인됨). "두 번"이라고 했지만 버전은 세 개가 나열됨 |
| `a1-litellm-phased-mig.md:69,89-100` | "config.yaml 모델은 API로 수정할 수 없음"은 UI에 대해서만 문서화돼 있음. `/model/new` 응답의 `.model_id` 필드도 문서화돼 있지 않음 |
| `7-keda-prometheus.md:24` | EKS가 제어 플레인 메트릭을 `metrics.eks.amazonaws.com`으로 노출하므로 "수집 불가"는 일부 구버전 정보일 수 있음 |
| `llm-coldstart-soci-*` | GPU 노드 프로비저닝 2-3분, DLC 15-30GB 수치는 레포 실측값과 다름. "Lambda가 SOCI를 자동 적용"한다는 설명도 확인하지 못함 |
| `3-gpu.md:193`, `2-create-eks.md:208-244` | eksctl 인터럽션 큐 이름, iamservice-role 정책 누락 주장 |
| `model-gpu-sizing.md` | g7e 서울 RI 가격($38,176 / $43,064) |
| `a6.diffusion-model-selection.md` | 리더보드 Elo 값 |

---

## 5. 매뉴얼과 일치함을 확인한 주요 항목

- **EC2 GPU 스펙:** g4dn(T4), g5(A10G), g6(L4), g6e(L40S), p4d(A100 40GB ×8), p5(H100 80GB ×8)
- **GPU 수치:** H100 SXM(1,979 TFLOPS FP8, 3.35 TB/s), RTX PRO 6000(96GB GDDR7, 1,597 GB/s), A100 80GB(2,039 GB/s)
- **`a3-gpu-trouble.md`:** DCGM diag 레벨과 소요 시간, Llama 3 논문 수치, Young 공식 계산
- **VPC CNI / Karpenter / eksctl:**
  - VPC CNI NetworkPolicy는 1.21.0 이상 필요
  - Karpenter 인터럽션 처리(2분 예고, SQS)
  - eksctl `karpenter:` 블록
- **vLLM v0.33.0:**
  - `--reasoning-parser=gemma4`, `VLLM_ENABLE_STARTUP_PLAN`, CUDA graph 기본값
  - `vllm bench serve` 플래그
  - 메트릭 `vllm:num_requests_waiting`, `vllm:kv_cache_usage_perc` 등
- **Hugging Face 모델:** `google/gemma-4-12B-it`, `RedHatAI/gemma-4-12B-it-FP8-Dynamic`, K-EXAONE, A.X K2, Solar Open 2
- **AWS 스토리지 / 이미지:**
  - Run:ai 4GiB 청크와 동시성 공식
  - S3 Express 서울 apne2-az3
  - SOCI 병렬 pull 블로그 수치와 Bottlerocket 기본값
- **LiteLLM:**
  - `silent_model`(미러링), `session_affinity`, `deployment_affinity_ttl_seconds`
  - `PATCH /model/{id}/update`, `STORE_MODEL_IN_DB`
- **Bedrock / Claude Code:**
  - Bedrock 추론 프로파일 ID: `us.` / `global.anthropic.claude-opus-5-5` 등
  - Claude Code: `ANTHROPIC_BASE_URL`, `apiKeyHelper`, `ANTHROPIC_DEFAULT_*_MODEL`, `CLAUDE_CODE_SUBAGENT_MODEL`
- **Istio / LBC:**
  - Istio 1.32 `consistentHash.httpHeaderName`, ringHash 기본값, native sidecar
  - LBC Ingress 어노테이션(idle timeout, ssl-policy 등)
- **KEDA:** 2.21의 `pollingInterval`, `cooldownPeriod`, `fallback`, `behavior`
- **DCGM Exporter:** 4.9.0 메트릭 이름과 values 형식
- **promptfoo:** redteam 플러그인 14종, `language`/`frameworks` 설정
- **RAG / Diffusion:** RAGAS 지표 설명, 디퓨전 모델 라이선스와 arXiv 출처
- **레포 내부 일관성:** 메인 트랙의 공유 이름이 일관됨(`llm-serving`, `gemma4-12b-vllm`, 포트 8000, `gemma-4-12b`, `litellm:4000`). 예외는 `10-lws`, `a1-litellm-phased-mig`, `a8`, `eks_s3` 가이드로, 이들은 독자적인 네이밍을 씀

---

## 6. 기계적 점검

| 항목 | 결과 |
|---|---|
| 레포 내부 링크 | 깨진 링크 없음 |
| 코드 펜스 짝 | 모두 정상 |
| `src/DiT/app.py` 문법 | 정상 |
| readme에 연결되지 않은 레슨 | `4-vllm-optimized.md`, `4-network-optimization.md`, `a1-litellm.md`, `a6.diffusion-model-selection.md`(Appendix가 A5 다음 A7로 넘어감), `claude-litellm.md`, `eks_s3_fast_model_loading_full_guide.md`, `llm-coldstart-soci-blog-outline.md`, `llm-coldstart-soci-karpenter-v2.md`, `rag_considerations-v6.md` |
| 기타 | `src/DiT/__pycache__`가 untracked 상태임. `.gitignore`에 추가 권장 |
| `4-vllm-optimized.md:14` | "실제 클러스터에서 검증하지 않았습니다"라고 명시됨. `6-optimize-nodepool`과 SOCI NodePool 내용이 중복됨 |

---

## 7. 권장 수정 우선순위

1. **사실 오류:**
   - #32-36 사이징·TCO 수치와 결론
   - #5-6 GPU 스펙
   - #36 존재하지 않는 모델
   - #39 Llama Guard 한국어 지원
   - #19-20 vLLM/Ray 설명
   - #10 IPVS
2. **동작 불가:**
   - `a4-dra.md`, `a2-efa` 메트릭
   - 잘린 URL (#27, #43)
   - SSH 터널과 키 (#30-31)
   - #11-14 S3 / Karpenter / 테인트
   - #16 `--device`
   - #21-22 SOCI
3. **보안:** LiteLLM 버전 상향, `a8`의 하드코딩된 키와 HTTP 노출, CFN의 SSH 0.0.0.0/0
4. **일관성:**
   - VS Code 비밀번호, 볼륨 이름, 콜드스타트 수치 근거
   - readme 링크 누락(A6 등)
