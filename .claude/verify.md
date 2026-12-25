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
| `cf/inf-vpc.yaml:185-290` | eksctl 최소 IAM 문서(github.com/eksctl-io/eksctl `userdocs/src/usage/minimum-iam-policies.md`)를 근거로 SG 삭제·Revoke, `ec2:TerminateInstances`, `iam:CreateServiceLinkedRole`, `s3:DeleteBucket` 등을 추가하고 중복을 지움 | C1을 건너뛰어 이 역할로 eksctl 생성·삭제를 실행해 보지 않음. 1-1의 C1 재테스트에서 확인 |
| `cf/inf-vpc.yaml:374-375` | UserData의 `sleep 5` 뒤에 `config.yaml`을 수정하는데, 그때 파일이 아직 없을 수 있음(경쟁 조건) | 부팅 타이밍 테스트가 필요함 |
| `9-promptfoo-security.md` | 레슨 설정 그대로의 전체 스캔(588개)은 실행하지 못함. promptfoo 이메일 등록이 필요함. 로컬 gemma로 생성·채점한 축소 스캔(10개)만 통과 | 이메일은 사용자 정보라 테스트에서 넣지 않음 |
| `10-llm-guardrail.md` | 실행 가능한 절차가 없음. 가드 모델 배포 매니페스트, `llama_guard_guardrail.py`가 없고 예시 모델이 Qwen2.5-72B임. Llama Guard는 HF gated 모델 | 설계 문서라 작성자가 범위를 정해야 함 |
| `11.llm-observability-llmops.md` | Ingress(ALB + ACM, 도메인) 경로는 테스트하지 않음. port-forward 접속만 확인함 | ACM 인증서와 도메인이 없음 |
| C14 TensorRT-LLM | readme가 다른 저장소(`eks-agentic-ai`)의 레슨을 가리켜 이번 테스트 범위에서 제외함 | 이 저장소의 파일이 아님 |
| `ec2-litellm.md:57` | `main-latest` 유동 태그를 사용함 | `litellm-container-update.md`의 자동 업데이트 방식과 연계되므로 작성자가 결정해야 함 |
| `a8-litellm-proxy.md` | 인터넷에 HTTP로 노출됨. 네이밍(default ns, `litellm-service`, `app: litellm`)이 메인 트랙과 다름. Gateway API CRD와 LBC Gateway CRD 설치 단계가 없음 | 설계 선택이거나 범위 밖 |
| `promptfoo-llm-benchmark.md:129-130,243` | latency 10초 assert와 5-8초 SLA는 약 20 tok/s 출력 속도로 달성할 수 없음 | 목표값은 작성자 판단 |
| `readme.md:62` | 제목에 GPT-4o-mini를 그대로 표기함(현재 Deprecated) | 벤치마크 본문에 노트를 추가함. 제목은 작성자 판단 |
| `src/DiT` | 쿠키 인증 도입 시 CSRF 방어 필요. DB insert 실패 시 S3 객체가 고아로 남음. 잘못된 pubsub 메시지 하나로 스트림이 종료됨 | 코드 설계 변경이 필요함 |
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

## 2. 출처 재확인 결과 남은 항목

W1~W22는 1차 출처(공식 문서, GitHub API, 레지스트리, 논문, 데이터시트)로 확인해 레슨에 반영했다. WebSearch는 프록시가 거부해서 curl, WebFetch, GitHub API로 찾았다. 남은 항목은 다음과 같다.

| # | 위치 | 상태 | 찾아본 곳 |
|---|---|---|---|
| W14 | `a6.diffusion-model-selection.md` "2. 오픈 웨이트 모델 정리" | 표는 "2026년 11월 기준" 스냅샷이라 그대로 둠. 2026-12-25에 다시 보니 점수가 ±6점 안에서 바뀌었고(신뢰구간 ±10~16 안), ERNIE-Image, HunyuanImage 3.0, Qwen-Image-Edit-2511은 오픈 웨이트 보드에서 빠짐. 새 1위는 Ming-Image-0.2-Design(1094, 2026-11). 표를 갱신할지, 새 모델의 라이선스를 넣을지는 작성자 판단 | artificialanalysis.ai/image/leaderboard/text-to-image/open-weights, /editing/open-weights |
| W18 | `11.gpu-monitoring.md:46,325,347` | L40S 스로틀링 공식 온도는 없음. 46행은 "운영상 경고 기준"으로 고치고 `nvidia-smi -q -d TEMPERATURE`로 확인하게 함. 325, 347행의 85°C 알림 기준은 운영 기준이라 그대로 둠 | NVIDIA L40S Product Brief PB-11470-001_v02(PNY 미러), forums.developer.nvidia.com/t/346424 |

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
