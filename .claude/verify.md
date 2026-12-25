# infer-on-eks 콘텐츠 검증 보고서 (미해결 항목)

- 최초 검증: 2026-12-25 (공식 매뉴얼, 업스트림 소스, 모델 카드, 데이터시트를 직접 가져와 대조)
- 수정 반영: 2026-12-25
  - 확인된 오류 44건은 모두 레슨에 반영했고, 이 문서에서 삭제했습니다.
  - 경고 중 수정한 항목도 삭제했습니다.
- 실측 반영: 2026-12-25 ssh-gate 테스트(C2~C11)
  - 실측과 실행으로 확인한 항목(C6 측정값, S3 Express 로딩, Langfuse 배포, W4, W7, W10, W11, W12, W13)은 레슨에 반영하고 이 문서에서 삭제했습니다.
- 이 문서에 남은 것은 세 종류입니다.
  1. 아직 수정하지 않은 항목
  2. 실측이 필요한 항목
  3. WebSearch로 다시 검증해야 하는 항목
- 검증 범위 밖: 최초 검증 이후에 추가된 `lesson/claude/*` 파일(`claude-websearch-tool.md`, `agentcore-websearch.md`, `litellm-container-update.md`, `readme.md`)

---

## 1. 미수정 항목 (판단, 실측, 테스트 필요)

| 위치 | 내용 | 수정하지 않은 이유 |
|---|---|---|
| `2-create-eks.md:63`, `3-gpu.md:7` | K8s 1.34는 2026-12-02에 표준 지원이 끝나 연장 지원 비용이 발생함. 1.35로 올리려면 Karpenter 1.9 이상이 필요함 | 버전 상향은 Karpenter 업그레이드와 테스트가 필요함 |
| `cf/inf-vpc.yaml:191-299` | IAM 정책에 `ec2:DeleteSecurityGroup`, `ec2:TerminateInstances`, `iam:CreateServiceLinkedRole` 등이 없어 eksctl 삭제가 실패할 수 있음. `ec2:AuthorizeSecurityGroupIngress`가 중복됨 | 실제로 필요한 최소 권한을 eksctl 생성/삭제로 확인해야 함 |
| `cf/inf-vpc.yaml:374-375` | UserData의 `sleep 5` 뒤에 `config.yaml`을 수정하는데, 그때 파일이 아직 없을 수 있음(경쟁 조건) | 부팅 타이밍 테스트가 필요함 |
| `9-promptfoo-security.md` | 레슨 설정 그대로의 전체 스캔(588개)은 실행하지 못함. promptfoo 이메일 등록이 필요함. 로컬 gemma로 생성·채점한 축소 스캔(10개)만 통과 | 이메일은 사용자 정보라 테스트에서 넣지 않음 |
| `10-llm-guardrail.md` | 실행 가능한 절차가 없음. 가드 모델 배포 매니페스트, `llama_guard_guardrail.py`가 없고 예시 모델이 Qwen2.5-72B임. Llama Guard는 HF gated 모델 | 설계 문서라 작성자가 범위를 정해야 함 |
| `11.llm-observability-llmops.md` | Ingress(ALB + ACM, 도메인) 경로는 테스트하지 않음. port-forward 접속만 확인함 | ACM 인증서와 도메인이 없음 |
| `model-gpu-sizing.md:14` | 모델명 `Qwen3.8-27B`가 실제 출시된 이름인지 확인되지 않음 | 근거 자료가 없어 그대로 둠 |
| C14 TensorRT-LLM | readme가 다른 저장소(`eks-agentic-ai`)의 레슨을 가리켜 이번 테스트 범위에서 제외함 | 이 저장소의 파일이 아님 |
| `2-create-eks.md:185` | CLB 관련 태그 설명이 부정확할 수 있음(`karpenter.sh/discovery`는 CLB와 무관) | 근거가 추론뿐이라 모호함 |
| `a4-dra.md` | DRA 차트 버전을 AWS 문서 기준인 0.4.1로 둠. 업스트림 문서 사이트는 v0.5.1 | OCI 레지스트리에 0.5.1 차트가 있는지 확인하지 못함 |
| `6-optimize-cold-start.md:5` | "GPU 사용률이 항상 100% 근처"는 과장된 표현임 | 대체할 근거 매뉴얼이 없음 |
| `llm-coldstart-soci-karpenter-v2.md:1,9-15`, `llm-coldstart-soci-blog-outline.md:16` | 제목 "7분→1분대", 단계별 시간(노드 2-3분), DLC 15-30GB가 레포 실측값(노드 65초, 이미지 9.7GB)과 다름 | 블로그 서술이라 실측 후 정리 필요 |
| `ec2-litellm.md:57` | `main-latest` 유동 태그를 사용함 | `litellm-container-update.md`의 자동 업데이트 방식과 연계되므로 작성자가 결정해야 함 |
| `a8-litellm-proxy.md` | 인터넷에 HTTP로 노출됨. 네이밍(default ns, `litellm-service`, `app: litellm`)이 메인 트랙과 다름. Gateway API CRD와 LBC Gateway CRD 설치 단계가 없음 | 설계 선택이거나 범위 밖 |
| `promptfoo-llm-benchmark.md:129-130,243` | latency 10초 assert와 5-8초 SLA는 약 20 tok/s 출력 속도로 달성할 수 없음 | 목표값은 작성자 판단 |
| `readme.md:62` | 제목에 GPT-4o-mini를 그대로 표기함(현재 Deprecated) | 벤치마크 본문에 노트를 추가함. 제목은 작성자 판단 |
| `src/DiT` | 쿠키 인증 도입 시 CSRF 방어 필요. DB insert 실패 시 S3 객체가 고아로 남음. 잘못된 pubsub 메시지 하나로 스트림이 종료됨 | 코드 설계 변경이 필요함 |
| 기타 | `src/DiT/__pycache__`가 untracked 상태임. `.gitignore` 추가 권장 | — |
| 기타 | `4-vllm-optimized.md:14`에 "실제 클러스터에서 검증하지 않았습니다"라고 명시됨. `6-optimize-nodepool`과 SOCI NodePool 내용이 중복됨 | 실측 필요 |
| readme 링크 | `4-vllm-optimized.md`, `4-network-optimization.md`, `a1-litellm.md`, `claude-litellm.md`, `eks_s3_fast_model_loading_full_guide.md`, `llm-coldstart-soci-*.md`, `rag_considerations-v6.md`가 readme에 연결돼 있지 않음 | 목차 구성은 작성자 판단 |

---

## 1-1. 재테스트 필요 항목 (2026-12-25 테스트 후 수정했지만 수정본 그대로는 실행하지 않음)

전체를 다시 돌릴 필요는 없고, 아래 항목만 C2 → C7, C9, C11 순서로 확인한다. 클러스터 생성과 정리를 포함해 약 3시간 걸린다. 시작 전에 ssh-gate에 인스턴스 프로파일을 다시 붙여야 한다.

| 장 | 파일 | 확인할 내용 |
|---|---|---|
| C1 | `cf/inf-vpc.yaml`, `1-create-vpc.md` | 키페어 파라미터를 뺀 스택 생성과 VS Code 서버 동작. 테스트에서는 C1을 건너뜀 (약 30분 추가) |
| C5 | `5-litellm.md`, `5-istio.md` | Terminating 파드 대기 루프, 디버그 로그 확인 뒤 다시 보내는 요청 |
| C6 | `6-optimize-s3.md` | AZ ID와 서브넷 조회 명령, `put-role-policy`(s3express), 디렉터리 버킷 정리 명령 |
| C7 | `7-keda-autoscaling-test.md` | CONCURRENCY=10에서 레플리카가 2에 머무는지 |
| C9 | `9-promptfoo-security.md` | `curl https://mise.run \| sh` 설치, `promptfoo config set email`, 이메일 등록 뒤 레슨 설정 그대로의 전체 스캔(588개). 업무 이메일은 사용자가 정한다 |
| C11 | `11.llm-observability-llmops.md` | 설치 전에 ng-x86을 3대로 늘리는 명령을 레슨 순서대로 실행 |

---

## 2. WebSearch 재검증 필요 항목

이번 검증 환경에서는 WebSearch를 쓸 수 없어서, 이미 아는 공식 URL을 직접 열어(WebFetch, curl) 확인했습니다. 아래는 **자료가 어디 있는지 모르거나, "없다"는 것을 확인해야 하거나, 최신 소식과 교차 확인이 필요한** 항목입니다.

| # | 위치 | 확인할 내용 | 검색 키워드 예시 |
|---|---|---|---|
| W1 | `a1-litellm.md:78,221`, `a1-litellm-phased-mig.md:291` | LiteLLM 악성 릴리스(1.82.7, 1.82.8, 1.107.0) 사고의 공식 권고문과 사고 횟수("두 번"이라 적었지만 버전은 3개). PyPI에서 삭제된 것만 확인함 | `litellm malicious release pypi 1.82.7`, `litellm supply chain incident` |
| W2 | `llm-coldstart-soci-blog-outline.md:66` | "AWS Fargate/Lambda에 SOCI 자동 적용" 사실 여부. 알려진 것은 ECS on Fargate뿐임 | `SOCI lazy loading Lambda`, `SOCI Fargate support` |
| W3 | `llm-coldstart-soci-karpenter-v2.md:161` | SOCI Index Manifest v2가 프라이빗 레지스트리에 Referrers API 지원을 요구하는지 | `soci index manifest v2 registry requirements` |
| W5 | `4-vllm.md:196` | Gemma 4 12B를 지원하는 vLLM 최소 버전("0.23.0 이상")의 근거 | `vllm gemma 4 support release` |
| W6 | `model-gpu-sizing.md:13` | "Gemma 4 31B는 Gemini Flash의 형제 모델" 주장의 근거 | `Gemma 4 Gemini relationship` |
| W8 | `promptfoo-llm-benchmark.md:101` | `gemini-2.5-flash`가 `gemini-3.5-flash-lite`로 리다이렉트된다는 내용. promptfoo 문서에서만 확인했고 Google 공식 공지로는 확인하지 못함 | `gemini-2.5-flash deprecation redirect` |
| W9 | `7-keda-prometheus.md:24` | EKS 제어 플레인 메트릭(`metrics.eks.amazonaws.com`)을 kube-prometheus-stack으로 수집하는 방법. 지금의 "수집 불가"가 구버전 정보인지 | `EKS control plane metrics prometheus scheduler controller-manager` |
| W14 | `a6.diffusion-model-selection.md` | Artificial Analysis 리더보드 Elo 값 | `artificial analysis text to image leaderboard` |
| W15 | `9-promptfoo-security.md` | promptfoo 전략 `jailbreak:hydra`의 존재 여부와 이름. `jailbreak:meta`, `jailbreak:composite`는 0.128.0 실행으로 확인함 | `promptfoo jailbreak:hydra strategy` |
| W16 | `a3-gpu-trouble.md` | Llama 3 논문 수치(466/47/419, 수동 개입 3회, 유효 학습 시간 90% 이상). 에이전트 기억으로만 대조함 | arXiv 2407.21783 원문 |
| W17 | `12-gpu-selection.md` | L40S와 RTX 6000 Ada 데이터시트 수치. 이 두 GPU는 데이터시트를 직접 가져오지 않음 | `L40S datasheet`, `RTX 6000 Ada datasheet` |
| W18 | `a3-gpu-trouble.md` 또는 `12-gpu-selection.md` | L40S 85°C 스로틀 수치 | `L40S thermal throttle temperature` |
| W19 | `claude-litellm.md:3` | Claude Code 로그인 화면의 게이트웨이 메뉴가 조직이 배포한 경우에만 나타나는지 | `claude code llm gateway login screen` |
| W20 | `cf/inf-vpc.yaml` | eksctl 클러스터 생성·삭제에 필요한 최소 IAM 권한(§1 IAM 항목의 근거) | `eksctl minimum iam policies` |
| W21 | `a4-dra.md` | `dra-driver-nvidia-gpu` 최신 차트 버전(0.5.x)이 OCI 레지스트리에 있는지 | `dra-driver-nvidia-gpu helm chart 0.5` |
| W22 | `lesson/claude/*` | 최초 검증 이후 추가된 파일 전체(AgentCore 웹 검색, Claude 웹 검색 도구, LiteLLM 컨테이너 업데이트) | — |

---

## 3. 참고: 이번에 적용한 수정의 성격

- **레슨에서 수치나 결론이 바뀐 곳:**
  - `model-gpu-sizing.md`, `gpu-llm-throughput-calculation-guide.md`, `promptfoo-llm-benchmark.md`
  - RTX PRO 6000 대역폭(1,597 GB/s) 기준으로 인스턴스를 34대로 다시 산정함
  - 절감률이 45%에서 약 7%(2xlarge)로 바뀜. 4xlarge는 실측 RI 단가로 약 10% 증가
- **실측값이 아닌 곳에는 레슨에 "예시 값", "계산값", "실측 아님"을 명시함:**
  - `3-gpu.md`의 `nvidia-smi` 출력
  - SOCI 벤치마크 표
  - `6-optimize-vllm-launch.md`의 단축 시간
- **실제 배포나 실행은 하지 않음.** 대상은 새 `a4-dra.md` 매니페스트, CFN 변경, a8 Gateway 설정 등입니다. 매뉴얼 기준으로 수정했으므로 실제 클러스터 검증을 권장합니다.
