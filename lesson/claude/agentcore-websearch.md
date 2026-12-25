## Claude Code WebSearch - Bedrock AgentCore Web Search 연동 ##

### 왜 따로 붙여야 하나 ###

| 도구 | 하는 일 | Bedrock 에서 |
| :--- | :--- | :--- |
| WebSearch | 키워드로 **어디에 있는지 찾음** (제목·URL 목록). 페이지 내용은 가져오지 않음 | ❌ 미지원 |
| WebFetch | 주소를 아는 페이지의 **내용을 읽음** | ✅ 사용 가능 |

* Claude Code 의 WebSearch 는 Anthropic 의 웹 검색 백엔드에서 실행되는 서버 측 기능이며, 공식 문서에 "WebSearch isn't available on Amazon Bedrock" 으로 명시되어 있습니다. ([Claude Code tools reference](https://code.claude.com/docs/en/tools-reference.md), [Bedrock tool use](https://docs.aws.amazon.com/bedrock/latest/userguide/model-parameters-anthropic-claude-messages-tool-use.html): "`web_search_20250305` server tool is not supported on Amazon Bedrock")
* 즉 Bedrock 환경에서는 URL 을 알고 있는 페이지만 읽을 수 있고, 모르는 자료·최신 정보는 찾을 수 없습니다. 검색이 필요하면 MCP 검색 서버를 붙이거나, 이 문서처럼 게이트웨이(LiteLLM)에서 AgentCore Web Search 로 대신 처리합니다.

| Claude Code 엔드포인트 | 웹 검색 | 비용 |
| :--- | :--- | :--- |
| Claude API, Claude Platform on AWS, Google Cloud, Microsoft Foundry | ✅ 제공 | Claude API 기준 1,000 건당 $10 + 토큰 비용 ([Web search tool](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool)) |
| Amazon Bedrock | ❌ 미제공 | — |
| Bedrock + AgentCore Web Search (이 문서) | ✅ 직접 연동 | 월 5,000 건 무료, 이후 1,000 건당 $7 |

### 설정 ###

LiteLLM 설정만으로는 동작하지 않습니다. AWS 에 AgentCore Gateway 를 먼저 만들어야 합니다.

```
Claude Code → LiteLLM (EC2) → AgentCore Gateway (MCP) → Web Search Tool
               EC2 IAM 역할로 SigV4 서명     Gateway 서비스 역할로 검색 호출
```

> [!NOTE]
> 1~4단계는 리소스를 만드는 작업이라 EC2 역할로는 권한이 부족합니다.
> AWS 콘솔 우측 상단의 **CloudShell** 에서 콘솔 로그인 권한으로 실행합니다. (리전은 `us-east-1`)
>
> EC2 역할은 **수정하지 않습니다.** EC2 역할이 Gateway 를 호출할 수 있도록 4단계에서 Gateway 쪽에 리소스 정책을 붙입니다.

#### 1. Gateway 서비스 역할 생성

Gateway 가 Web Search 를 호출할 때 사용하는 역할입니다. ([AWS 문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-add-target-api-target-config.html))

```
REGION=us-east-1
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

cat > trust.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "bedrock-agentcore.amazonaws.com" },
    "Action": "sts:AssumeRole",
    "Condition": {
      "StringEquals": { "aws:SourceAccount": "$ACCOUNT_ID" },
      "ArnLike": { "aws:SourceArn": "arn:aws:bedrock-agentcore:$REGION:$ACCOUNT_ID:gateway/*" }
    }
  }]
}
EOF

cat > perm.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow", "Action": "bedrock-agentcore:InvokeGateway",
      "Resource": "arn:aws:bedrock-agentcore:$REGION:$ACCOUNT_ID:gateway/*" },
    { "Effect": "Allow", "Action": "bedrock-agentcore:InvokeWebSearch",
      "Resource": "arn:aws:bedrock-agentcore:$REGION:aws:tool/web-search.v1" }
  ]
}
EOF

aws iam create-role --role-name agentcore-websearch-gateway-role \
  --assume-role-policy-document file://trust.json
aws iam put-role-policy --role-name agentcore-websearch-gateway-role \
  --policy-name websearch --policy-document file://perm.json
```

#### 2. Gateway 생성 (IAM 인증, MCP)

```
aws bedrock-agentcore-control create-gateway \
  --name litellm-websearch \
  --role-arn arn:aws:iam::$ACCOUNT_ID:role/agentcore-websearch-gateway-role \
  --protocol-type MCP \
  --authorizer-type AWS_IAM \
  --region $REGION
```

Gateway ID 는 직접 정하는 값이 아니라 생성 시 자동으로 부여됩니다. 출력의 `gatewayId`, `gatewayArn`, `gatewayUrl` 을 복사해 둡니다. 나중에 다시 확인하려면 다음 명령을 사용합니다.

```
aws bedrock-agentcore-control list-gateways --region $REGION

GATEWAY_ID=$(aws bedrock-agentcore-control list-gateways --region $REGION \
  --query "items[?name=='litellm-websearch'].gatewayId" --output text)

aws bedrock-agentcore-control get-gateway --gateway-identifier "$GATEWAY_ID" --region $REGION \
  --query "{arn:gatewayArn,url:gatewayUrl,status:status}"
```

> [!NOTE]
> [콘솔 생성 가이드](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-create-console.html)의 **Inbound Auth** 선택지는 Cognito 빠른 생성과 기존 IdP(JWT) 두 가지뿐이고, IAM(SigV4) 선택지는 없습니다. IAM 인증 Gateway 는 위처럼 CLI(CloudShell)로 생성합니다. 콘솔은 생성된 Gateway 의 ID·URL·타겟 상태를 확인하는 용도로 사용합니다.
> 옵션 이름이 맞지 않으면 `aws bedrock-agentcore-control create-gateway help` 로 확인합니다.

#### 3. Web Search 타겟 추가

```
GATEWAY_ID=<2단계의 gatewayId>

aws bedrock-agentcore-control create-gateway-target \
  --gateway-identifier "$GATEWAY_ID" \
  --name web-search-tool \
  --target-configuration '{"mcp":{"connector":{"source":{"connectorId":"web-search"},"configurations":[{"name":"WebSearch","parameterValues":{}}]}}}' \
  --credential-provider-configurations '[{"credentialProviderType":"GATEWAY_IAM_ROLE"}]' \
  --region $REGION

# 상태가 READY 가 될 때까지 확인
aws bedrock-agentcore-control list-gateway-targets --gateway-identifier "$GATEWAY_ID" --region $REGION
```

#### 4. Gateway 리소스 정책으로 EC2 역할 허용

LiteLLM 은 EC2 역할로 Gateway 를 호출합니다. EC2 역할을 수정하는 대신 Gateway 에 리소스 기반 정책을 붙여 EC2 역할의 호출을 허용합니다. [AWS 문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/resource-based-policies.html)의 정책 평가 규칙상 IAM 정책에 내용이 없어도(Silent) 리소스 정책이 허용하면 호출이 허용됩니다.

```
LiteLLM (EC2 역할, 수정 없음) → Gateway [리소스 정책: EC2 역할 허용] → (서비스 역할) → Web Search
```

EC2 에서 `aws sts get-caller-identity` 를 실행하면 `arn:aws:sts::<계정ID>:assumed-role/<EC2역할명>/i-xxxx` 형식으로 역할명을 확인할 수 있습니다.

```
GATEWAY_ARN=$(aws bedrock-agentcore-control get-gateway --gateway-identifier "$GATEWAY_ID" \
  --region $REGION --query gatewayArn --output text)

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
  --resource-arn "$GATEWAY_ARN" --policy file://gw-policy.json --region $REGION

# 확인
aws bedrock-agentcore-control get-resource-policy --resource-arn "$GATEWAY_ARN" --region $REGION
```

* `Resource` 에는 Gateway 의 정확한 ARN 을 넣습니다. `"*"` 는 검증 오류가 납니다.
* 리소스 정책은 문서상 CLI / SDK 로 관리합니다. (콘솔 방법은 문서에 없음)
* 실행하는 사용자에게 `bedrock-agentcore:PutResourcePolicy` 권한이 필요합니다.
* 다음 경우에는 리소스 정책으로도 허용되지 않습니다: 조직 SCP 가 `bedrock-agentcore` 를 막는 경우, EC2 역할 정책에 명시적 Deny 가 있는 경우. EC2 역할에 permissions boundary 가 걸려 있어도 막힐 수 있습니다.
* EC2 역할을 수정할 수 있는 환경이라면 리소스 정책 대신 EC2 역할에 `bedrock-agentcore:InvokeGateway` (Resource: Gateway ARN) 를 추가해도 됩니다.

#### 5. LiteLLM 설정 및 재시작

EC2 의 `~/litellm/config.yaml` 에 추가합니다.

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
      api_base: <2단계의 gatewayUrl>      # https://<id>.gateway.bedrock-agentcore.us-east-1.amazonaws.com/mcp
```

* AWS 키를 넣지 않으면 LiteLLM 이 기본 자격 증명 체인(환경변수 → 프로파일 → EC2 인스턴스 역할)으로 SigV4 서명합니다. ([LiteLLM 문서](https://docs.litellm.ai/docs/search/agentcore))
* LiteLLM 이 호출하는 도구 이름 기본값은 `web-search-tool___WebSearch` 입니다. 3단계 타겟 이름을 `web-search-tool` 이 아닌 다른 이름으로 만들었다면 `litellm_params` 에 `tool_name: <타겟이름>___WebSearch` 를 지정합니다.

```
sudo docker restart litellm-proxy
sudo docker logs --tail 30 litellm-proxy
```

로컬 PC 에서 Claude Code 를 다시 실행하고 웹 검색이 필요한 질문으로 확인합니다.

#### 주의 사항

| 항목 | 내용 |
| :--- | :--- |
| 리전 | Web Search Tool 지원 리전: `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-west-1`, `ap-southeast-1`, `ap-southeast-2`, `ap-northeast-1`(도쿄), `us-gov-west-1`. 서울(`ap-northeast-2`)은 미지원 ([Web Search Tool 문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-target-connector-web-search-tool.html)). Bedrock 모델 리전과 같을 필요는 없으며 EC2 가 서울에 있어도 무관 |
| 질의 제한 | 질의 1회 최대 200자, 결과 1~25개 (기본 10개). 질의는 AWS 밖 서드파티 검색엔진으로 나가지 않음 |
| 비용 | 매월 5,000 건 무료, 이후 1,000 건당 $7.00 (건당 $0.007). 무료량은 상용 리전 전체와 같은 AWS Organization 계정끼리 공유. Gateway 호출(InvokeTool)은 1,000 건당 $0.005 별도 ([요금](https://aws.amazon.com/bedrock/agentcore/pricing/)). AWS Budgets 에 zero-spend budget 을 만들어 알림 설정 권장 |
| 출처 표시 | 이용 약관상 검색 결과를 사용자에게 보여 줄 때 출처 링크를 함께 표시해야 함 |
| LiteLLM 버전 | `search_provider: agentcore` 는 **v1.99.0 이상** 필요 (`websearch_interception` 훅 자체는 v1.81.0 부터, 가로챈 검색 비용의 호출 키 청구는 v1.97.0 에서 수정). 보안 권고(GHSA-pr9m-xfj5-j534, GHSA-6g5v-v6mm-qqfv) 때문에 v1.108.35(LTS), v1.112.9, v1.113.7, v1.114.1 이상 패치 버전 또는 v1.115.x 사용 권장 ([LiteLLM releases](https://github.com/BerriAI/litellm/releases)) |

#### 보안 통제 (필터링 · 로깅)

검색 질의에는 사용자가 묻는 내용이 그대로 담기므로, 보안이 중요한 환경에서는 검색 기능도 필터링하고 기록합니다. 이 구성(Claude Code → LiteLLM → AgentCore)에서는 다음 지점에서 통제할 수 있습니다.

| 계층 | 필터링 / 차단 | 로깅 / 감사 |
| :--- | :--- | :--- |
| Claude Code | `permissions.deny: ["WebSearch"]`, `WebFetch(domain:...)` 도메인 허용/차단. 관리형 설정(managed settings)으로 전사 강제 | PreToolUse hook 으로 호출 기록·차단, OpenTelemetry 로 도구 사용 수집 |
| LiteLLM | 가드레일로 요청·응답 검사 ([10-llm-guardrail](../10-llm-guardrail.md)) | 중앙 로깅, 키별 사용량 추적 |
| AgentCore Gateway | 타겟 단위 도메인 include/exclude 목록 (에이전트에게 보이지 않음), Cedar 정책 엔진, Interceptor 로 매 호출 커스텀 코드 실행 | Interceptor 에서 질의 기록, CloudWatch 관측 |
| 네트워크 | Egress 프록시·방화벽으로 나가는 도메인 제한 | 프록시 접근 로그 |

* **질의 검사(DLP):** 고객 정보·내부 코드명 등이 질의에 섞여 나가지 않도록 전송 전에 검사합니다. (LiteLLM 가드레일, AgentCore Interceptor 위치)
* **결과 도메인 제한:** 공식 문서 등 신뢰 도메인만 결과로 받아 검색 결과를 통한 프롬프트 인젝션 위험을 줄입니다.
* **감사 로그:** 누가·언제·무엇을 검색했는지 남겨 사후 추적에 사용합니다.

#### 참고 사례 (AWS 기술 블로그)

| 글 | 관련 내용 |
| :--- | :--- |
| [GS리테일의 전사 AI Gateway 구축 사례 – 2부](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-02/) | Claude Code·Cowork 의 `web_search` 서버 툴을 Bedrock 이 HTTP 400 으로 거부하는 문제를 LiteLLM 게이트웨이 + AgentCore Web Search 로 해결. Client Side(MCP 직접 연결) vs Server Side(게이트웨이에서 가로채기) 비교, Virtual Key 단위 검색 비용 집계 |
| [GS리테일의 전사 AI Gateway 구축 사례 – 1부](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-01/) | Bedrock 연결에서는 Web Search·Files·Memory 등 1P 기능을 쓸 수 없어 게이트웨이에서 보완한 배경 |
| [Claude Apps Gateway on AWS 자세히 알아보기](https://aws.amazon.com/ko/blogs/tech/claude-apps-gateway-with-aws/) | Claude Apps Gateway 세션에서는 WebSearch 툴이 비활성화되는 제약 |
| [AgentCore CLI로 AI 에이전트 개발부터 배포까지](https://aws.amazon.com/ko/blogs/tech/bedrock-agentcore-cli/) | `gateway-connector` 로 web-search 커넥터를 게이트웨이에 연결 |
| [Amazon Bedrock 기반 Claude Code, 조직에서 안전하게 운영하기: LLM Gateway 구축 가이드](https://aws.amazon.com/ko/blogs/tech/bedrock-claude-code-llm-gw/) | Claude Code + Bedrock + LiteLLM 기본 구성 |
| [Amazon Bedrock에서 LLM 게이트웨이의 두 사각지대 메우기](https://aws.amazon.com/ko/blogs/tech/amazon-bedrock-litellm-integration/) | Bedrock + LiteLLM 연동 시 호출자 식별·모델 거버넌스 |
| [F&F의 LiteLLM 게이트웨이 운영 사례](https://aws.amazon.com/ko/blogs/tech/fnf-llm-gateway-on-amazon-bedrock/) | Bedrock 기반 LiteLLM 키 발급·비용 차단 운영 |

> GS리테일은 LiteLLM `async_pre_call_hook` 으로 직접 구현했고, 이 문서는 LiteLLM 내장 `websearch_interception` 콜백을 사용합니다. 방향(Server Side)은 같습니다.
