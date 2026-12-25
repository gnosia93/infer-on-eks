# [초안] 코드 한 줄 없이 Bedrock 위 Claude Code에 웹 검색 붙이기

### LiteLLM 내장 기능과 AgentCore Web Search, 그리고 IAM 역할을 바꿀 수 없을 때의 리소스 정책 패턴

> **작성 상태: 초안 (실측 전)**
> 본문의 설명과 설정은 2026-12 기준 공식 문서와 릴리스 노트로 검증했습니다. 실제 환경에서 측정해야 하는 항목은 `【실측 필요】`로 표시했습니다. 게시 전에 채워 넣어야 합니다.

---

## 들어가며

Amazon Bedrock으로 Claude Code를 쓰는 조직이 늘면서 자주 받는 질문이 있습니다. **"Claude Code에서 웹 검색이 안 되는데, 설정이 잘못된 건가요?"**

설정 문제가 아닙니다. Bedrock은 Claude Code의 WebSearch를 지원하지 않습니다. 이 공백을 LLM 게이트웨이에서 메운 사례로는 [GS리테일의 전사 AI Gateway 구축 사례](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-02/)가 있습니다. GS리테일은 LiteLLM 훅을 직접 개발해 Amazon Bedrock AgentCore Web Search를 연결했습니다.

이 글은 그 이후의 변화에 초점을 맞춥니다. 지금은 **LiteLLM에 내장된 기능만으로, 코드 개발 없이 설정만으로** 같은 구성을 만들 수 있습니다. 이 글에서는 다음 내용을 다룹니다.

* 왜 Bedrock에서는 웹 검색이 안 되는지 (WebSearch와 WebFetch의 차이, 엔드포인트별 지원 현황)
* LiteLLM 내장 `websearch_interception`과 AgentCore Web Search로 설정만으로 구성하는 방법
* **EC2 인스턴스 역할을 수정할 수 없는 환경**에서 Gateway 리소스 기반 정책으로 해결하는 패턴
* 버전, 콘솔, 리전 등 실제로 부딪히는 함정과 비용, 보안 통제

---

## 1. Bedrock의 Claude Code에는 왜 웹 검색이 없을까

### WebSearch와 WebFetch는 다른 기능입니다

| 도구 | 하는 일 | 실행 위치 | Bedrock에서 |
| :--- | :--- | :--- | :--- |
| **WebSearch** | 키워드로 **어디에 있는지 찾음** (제목·URL 목록). 페이지 내용은 가져오지 않음 | Anthropic의 웹 검색 백엔드 (서버 측) | ❌ |
| **WebFetch** | 주소를 아는 페이지의 **내용을 읽음** | 페이지를 가져와 별도 모델 호출로 읽음 | ✅ |

도서관에 비유하면 이렇습니다. WebSearch는 사서에게 "이런 내용의 책이 어디 있나요?"라고 묻는 것이고, WebFetch는 책 번호를 알고 서가에 가서 직접 펼쳐 보는 것입니다. Bedrock 환경은 **서가 번호를 외우고 있어야만 책을 찾을 수 있는 도서관**입니다.

Claude Code 문서는 이 점을 명시합니다.

> "WebSearch runs a query against Anthropic's web search backend ... **WebSearch isn't available on Amazon Bedrock.**"
> — [Claude Code Tools reference](https://code.claude.com/docs/en/tools-reference.md)

Bedrock 문서에도 같은 내용이 있습니다.

> "The Anthropic `web_search_20250305` server tool is not supported on Amazon Bedrock."
> — [Bedrock: Anthropic Claude tool use](https://docs.aws.amazon.com/bedrock/latest/userguide/model-parameters-anthropic-claude-messages-tool-use.html)

### 엔드포인트별 지원 현황

| Claude Code 엔드포인트 | 웹 검색 | 비용 |
| :--- | :--- | :--- |
| Claude API | ✅ | 1,000건당 $10 + 토큰 비용 |
| Claude Platform on AWS, Claude Models on Google Cloud (Anthropic managed), Microsoft Foundry (hosted on Anthropic) | ✅ | — |
| Claude Models on Google Cloud (Google managed), Microsoft Foundry (hosted on Azure) | ✅ 기본 버전(`web_search_20250305`)만 | — |
| **Amazon Bedrock** | ❌ | — |
| Bedrock + AgentCore Web Search (이 글) | ✅ 직접 연동 | 월 5,000건 무료, 이후 1,000건당 $7 |

출처: [Anthropic Web search tool](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool), [AgentCore 요금](https://aws.amazon.com/bedrock/agentcore/pricing/)

---

## 2. 해결 방향: 게이트웨이에서 가로채기

Claude Code는 웹 검색이 필요하면 `web_search` 서버 툴을 요청에 담아 보냅니다. 이 요청을 Bedrock에 그대로 넘기면 지원하지 않는 툴 타입이라 HTTP 400이 납니다. 해결책은 **게이트웨이가 이 요청을 가로채 검색을 대신 실행하고, 결과를 모델에 돌려주는 것**입니다.

```
Claude Code ──> LiteLLM (websearch_interception)
                   ├─ 모델 호출 ──────────────> Amazon Bedrock (Claude)
                   └─ 검색 실행 ──(SigV4)──> AgentCore Gateway (MCP) ──> Web Search Tool
```

GS리테일 사례에서는 이 방식을 **Server Side**라고 부르며 Client Side 방식(클라이언트에 MCP를 직접 등록)과 비교했습니다. Server Side를 고른 이유는 클라이언트 설정을 바꿀 필요가 없고 검색 비용까지 게이트웨이에서 집계할 수 있기 때문입니다. 자세한 비교는 원문을 참고하세요.

### 그때는 개발해야 했고, 지금은 설정이면 됩니다

LiteLLM 릴리스 이력([GitHub Releases](https://github.com/BerriAI/litellm/releases))을 보면 내장 기능이 단계적으로 갖춰졌습니다.

| 시점 | LiteLLM | 변화 |
| :--- | :--- | :--- |
| 2026-01 | v1.81.0 | `websearch_interception` 훅 추가 ("Claude Code - Add Websearch support") |
| 2026-03 ~ 04 | v1.82.x, v1.83.7 | thinking 사용 시 실패, 스트리밍 시 비용 로깅 누락 수정 |
| 2026-08 | v1.97.0 | 가로챈 검색 비용을 **호출한 키에 청구**하도록 수정 |
| 2026-09 | **v1.99.0** | **AgentCore 웹 검색 provider 정식 포함** |

AgentCore provider가 정식 릴리스에 들어간 것은 2026년 9월입니다. 그 전에 같은 구성을 원했다면 직접 개발하는 것이 자연스러운 선택이었습니다.

---

## 3. 설정만으로 구성하기

> 전체 명령어는 [AgentCore Web Search 연동 가이드](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/claude/agentcore-websearch.md)에 정리했습니다. 여기서는 흐름과 핵심만 설명합니다.

**전제 환경**
* LiteLLM 프록시는 EC2에서 Docker 컨테이너로 실행하고, Bedrock 호출에는 EC2 인스턴스 역할을 사용합니다.
* AgentCore 리소스는 `us-east-1`에 만듭니다. 이유는 5장의 리전 항목에서 설명합니다.
* 리소스 생성은 AWS CloudShell에서 콘솔 로그인 권한으로 실행합니다.

### 3-1. Gateway 서비스 역할

Gateway가 Web Search를 호출할 때 assume하는 역할입니다. 필요한 권한은 두 가지입니다([문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-add-target-api-target-config.html)).

```json
{
  "Statement": [
    { "Effect": "Allow", "Action": "bedrock-agentcore:InvokeGateway",
      "Resource": "arn:aws:bedrock-agentcore:<REGION>:<ACCOUNT_ID>:gateway/*" },
    { "Effect": "Allow", "Action": "bedrock-agentcore:InvokeWebSearch",
      "Resource": "arn:aws:bedrock-agentcore:<REGION>:aws:tool/web-search.v1" }
  ]
}
```

`InvokeWebSearch`의 리소스는 내 계정이 아니라 **AWS 소유 ARN**(`aws:tool/web-search.v1`)이라는 점에 주의합니다.

### 3-2. Gateway 생성 (IAM 인증)과 Web Search 타깃

```bash
aws bedrock-agentcore-control create-gateway \
  --name litellm-websearch \
  --role-arn arn:aws:iam::$ACCOUNT_ID:role/agentcore-websearch-gateway-role \
  --protocol-type MCP --authorizer-type AWS_IAM --region us-east-1

aws bedrock-agentcore-control create-gateway-target \
  --gateway-identifier "$GATEWAY_ID" --name web-search-tool \
  --target-configuration '{"mcp":{"connector":{"source":{"connectorId":"web-search"},"configurations":[{"name":"WebSearch","parameterValues":{}}]}}}' \
  --credential-provider-configurations '[{"credentialProviderType":"GATEWAY_IAM_ROLE"}]' \
  --region us-east-1
```

Gateway ID는 생성할 때 자동으로 부여됩니다. 출력에 나오는 `gatewayId`, `gatewayArn`, `gatewayUrl`을 이후 단계에서 사용합니다.

### 3-3. LiteLLM 설정

```yaml
litellm_settings:
  callbacks: ["websearch_interception"]
  websearch_interception_params:
    enabled_providers: ["bedrock"]
    search_tool_name: agentcore-search

search_tools:
  - search_tool_name: agentcore-search
    litellm_params:
      search_provider: agentcore
      api_base: https://<gateway-id>.gateway.bedrock-agentcore.us-east-1.amazonaws.com/mcp
```

* AWS 키를 넣지 않으면 LiteLLM이 기본 자격 증명 체인(환경변수 → 프로파일 → EC2 인스턴스 역할)으로 SigV4 서명합니다. 서명 리전은 Gateway 호스트명에서 가져옵니다([LiteLLM 문서](https://docs.litellm.ai/docs/search/agentcore)).
* 호출하는 도구 이름 기본값은 `web-search-tool___WebSearch`입니다. 타깃 이름을 바꿨다면 `tool_name: <타깃이름>___WebSearch`를 지정합니다.

**Claude Code 쪽은 아무것도 바꾸지 않습니다.**

`【실측 필요】` LiteLLM 로그에서 인터셉트가 동작하는 로그 예시, 그리고 Claude Code 화면에 검색 결과와 출처가 표시되는 스크린샷

---

## 4. EC2 역할을 바꿀 수 없을 때: Gateway 리소스 기반 정책

이 글에서 가장 강조하고 싶은 부분입니다.

LiteLLM이 EC2 인스턴스 역할로 Gateway를 호출하려면 보통 그 역할에 `bedrock-agentcore:InvokeGateway`를 추가합니다. 하지만 엔터프라이즈 환경에서는 **EC2 역할이 중앙에서 관리돼 수정할 수 없는 경우**가 많습니다. 흔히 떠올리는 대안은 두 가지인데, 둘 다 단점이 있습니다.

| 대안 | 문제 |
| :--- | :--- |
| 전용 IAM 사용자 액세스 키를 LiteLLM에 넣기 | 장기 키 관리 부담, 조직 정책상 IAM 사용자 생성 금지 |
| 새 역할로 AssumeRole 체이닝 (AWS 프로파일) | 프로파일이 컨테이너 전체에 적용돼 **Bedrock 호출까지 새 역할로 바뀜**, 설정 복잡 |

### 해법: 권한을 Gateway 쪽에 붙인다

AgentCore Gateway는 **리소스 기반 정책**을 지원합니다. [AWS 문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/resource-based-policies.html)의 정책 평가표를 보면, IAM 정책에 해당 권한이 없어도(Silent) 리소스 정책이 허용하면 **Allowed**입니다("Either Policy Can Allow").

```
LiteLLM (EC2 역할, 수정 없음) ──> Gateway [리소스 정책: EC2 역할 허용] ──(서비스 역할)──> Web Search
```

```bash
cat > gw-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "AWS": "arn:aws:iam::$ACCOUNT_ID:role/<EC2역할명>" },
    "Action": "bedrock-agentcore:InvokeGateway",
    "Resource": "$GATEWAY_ARN"
  }]
}
EOF

aws bedrock-agentcore-control put-resource-policy \
  --resource-arn "$GATEWAY_ARN" --policy file://gw-policy.json --region us-east-1
```

* EC2 역할도, Bedrock 호출 경로도 바뀌지 않고, 장기 키도 필요 없습니다.
* `Resource`에는 Gateway의 정확한 ARN을 넣어야 합니다. `"*"`는 검증 오류가 납니다.
* 조직 SCP가 `bedrock-agentcore`를 막고 있거나, EC2 역할에 명시적 Deny가 있으면 이 방법으로도 허용되지 않습니다. 문서의 Troubleshooting에도 "SCPs can override resource policies"라고 나옵니다. permissions boundary가 걸린 역할도 막힐 수 있습니다.

`【실측 필요】` 리소스 정책을 붙이기 전(AccessDenied)과 후(성공)의 호출 결과 비교

---

## 5. 실제로 부딪히는 함정

| 함정 | 내용 |
| :--- | :--- |
| **LiteLLM 버전** | `websearch_interception`은 v1.81.0부터 있지만 `search_provider: agentcore`는 **v1.99.0부터**입니다. 또한 v1.108.33 미만과 v1.109.0 ~ v1.112.8 버전에는 Critical 보안 권고(GHSA-pr9m-xfj5-j534, GHSA-6g5v-v6mm-qqfv)가 있습니다. **v1.108.35(LTS) 이상 또는 v1.112.9 이상**을 사용하세요 |
| **콘솔로는 IAM 인증 Gateway를 만들 수 없음** | [콘솔 생성 가이드](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-create-console.html)의 Inbound Auth 선택지는 Cognito 빠른 생성과 기존 IdP(JWT)뿐입니다. IAM(SigV4) Gateway는 CLI(CloudShell)로 만듭니다. 리소스 정책도 문서상 CLI와 SDK로만 관리합니다 |
| **서울 리전 미지원** | Web Search Tool 지원 리전은 `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-west-1`, `ap-southeast-1`, `ap-southeast-2`, `ap-northeast-1`, `us-gov-west-1`입니다([문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-target-connector-web-search-tool.html)). Bedrock 모델 리전과 같을 필요는 없고, EC2가 서울에 있어도 됩니다 |
| **도구 이름 규칙** | LiteLLM은 `<타깃이름>___WebSearch`를 호출합니다. 타깃 이름을 바꾸면 `tool_name`도 맞춰야 합니다 |
| **질의 제한** | 질의 1회 최대 200자, 결과 1~25개(기본 10개)입니다 |

---

## 6. 비용과 보안 통제

### 비용

| 항목 | 요금 |
| :--- | :--- |
| AgentCore Web Search | 월 5,000건 무료, 이후 1,000건당 $7 |
| Gateway 호출 (InvokeTool) | 1,000건당 $0.005 |
| (참고) Claude API 웹 검색 | 1,000건당 $10 + 토큰 비용 |

* 무료량은 상용 리전 전체에서 공유되고, **같은 AWS Organization의 계정끼리도 공유**됩니다. 매월 1일(UTC)에 초기화되며 이월되지 않습니다.
* 무료량을 넘겨도 차단되지 않고 계속 과금되므로 AWS Budgets에 zero-spend budget을 설정해 두는 것을 권장합니다.

`【실측 필요】` 검색 1회당 추가되는 입력 토큰량과 지연 시간 (검색 포함 응답 vs 미포함 응답)

### 보안 통제

검색 질의에는 사용자가 묻는 내용이 그대로 담깁니다. AgentCore Web Search는 질의를 서드파티 검색엔진으로 보내지 않고 **AWS 안에서만 처리**하는 것을 강조합니다("Queries never leave AWS"). 그래서 데이터 반출 심사에서 유리합니다. 이 구성에서는 여러 계층에서 통제를 추가할 수 있습니다.

| 계층 | 필터링 / 차단 | 로깅 / 감사 |
| :--- | :--- | :--- |
| Claude Code | `permissions.deny`, `WebFetch(domain:...)`, 관리형 설정으로 전사 강제 | PreToolUse hook, OpenTelemetry |
| LiteLLM | 가드레일로 요청·응답 검사 | 중앙 로깅, 키별 사용량·검색 비용 |
| AgentCore Gateway | 타깃 단위 도메인 include/exclude 목록, Cedar 정책 엔진, Interceptor | Interceptor 로깅, CloudWatch |

마지막으로 이용 약관상 검색 결과를 사용자에게 보여 줄 때는 **출처와 링크를 함께 표시**해야 합니다.

---

## 7. 정리

* Bedrock의 Claude Code에서 웹 검색이 안 되는 것은 설정 오류가 아니라 **플랫폼의 지원 범위** 문제입니다.
* LiteLLM v1.99.0 이상이면 `websearch_interception`과 `search_provider: agentcore`만으로, **코드 개발 없이** AgentCore Web Search를 연결할 수 있습니다.
* EC2 역할을 수정할 수 없다면 **Gateway 리소스 기반 정책**으로 해결합니다. 장기 키도, 역할 체이닝도 필요 없습니다.
* 버전(v1.99.0 이상, 보안 권고 반영 버전), CLI 생성, 지원 리전을 먼저 확인하세요.

### 참고 자료

* [AgentCore Web Search 연동 가이드 (전체 명령어)](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/claude/agentcore-websearch.md)
* [GS리테일의 전사 AI Gateway 구축 사례 – 1부](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-01/) / [2부](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-02/)
* [Claude Code Tools reference](https://code.claude.com/docs/en/tools-reference.md)
* [AgentCore Web Search Tool](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-target-connector-web-search-tool.html)
* [AgentCore 리소스 기반 정책](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/resource-based-policies.html)
* [LiteLLM AgentCore search](https://docs.litellm.ai/docs/search/agentcore)

---

### 게시 전 체크리스트

- [ ] 실제 환경에서 리소스 정책만으로 EC2 역할의 Gateway 호출 성공 확인
- [ ] LiteLLM 프록시 `config.yaml`의 `search_tools` 설정이 실제로 동작하는지 확인 (공식 문서 예시는 SDK 호출 위주)
- [ ] Claude Code 화면 캡처: 검색 결과와 출처 표시
- [ ] 지연 시간, 토큰 증가량 측정
- [ ] 1단계 `trust.json` 신뢰 정책을 공식 문서와 대조
- [ ] 게시 시점에 LiteLLM 최신 버전과 보안 권고 재확인
