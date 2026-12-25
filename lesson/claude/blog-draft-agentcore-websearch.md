# [초안] 에이전트코어 웹 검색으로 AI 에이전트에 최신 정보의 날개 달기

### Amazon Bedrock 환경에서 LLM이 URL을 기억하지 못하는 이유, 웹 검색이 필요한 순간, 그리고 LiteLLM 설정 몇 줄로 붙이는 방법

> **작성 상태: 초안 (실측 전)**
> 본문의 설명과 설정은 2026-12 기준 공식 문서와 릴리스 노트로 검증했습니다. 실제 환경에서 측정해야 하는 항목은 `【실측 필요】`로 표시했습니다. 게시 전에 채워 넣어야 합니다.

---

## 들어가며

Amazon Bedrock으로 Claude Code를 쓰는 개발자들에게 자주 듣는 말이 있습니다. **"웹은 읽히는데 검색은 안 돼요."**

맞는 말입니다. Bedrock의 Claude Code에는 웹 페이지를 읽는 **WebFetch**는 있지만, 웹을 검색하는 **WebSearch**는 없습니다. 그런데 많은 사용자가 이 두 기능의 차이를 잘 모릅니다. "웹에 접근할 수 있으니 됐다"고 생각하다가, 어느 순간 Claude가 엉뚱한 URL을 열거나 "찾을 수 없다"고 답하는 걸 보게 됩니다.

이 글에서는 다음 내용을 다룹니다.

* LLM이 URL을 "기억"하지 못하는 이유와, 검색이 없을 때 생기는 문제
* WebFetch만 있을 때 실제로 무엇이 막히는지
* 웹 검색이 특히 효과적인 유스케이스와, 반대로 WebFetch로 충분한 경우
* Amazon Bedrock AgentCore Web Search와 LiteLLM으로 **코드 개발 없이 설정만으로** 웹 검색을 붙이는 방법
* EC2 역할을 수정할 수 없는 환경을 위한 팁
* 웹 검색을 확실히, 믿을 수 있게 쓰는 프롬프트 팁과 `CLAUDE.md`·`settings.json` 설정
* Tavily, Brave 같은 외부 유료 검색 API와의 비교

> 게이트웨이에서 웹 검색 요청을 가로채는 구조 자체(Client Side와 Server Side 비교, 사용량 추적, 보안 경계)는 [GS리테일 AI Gateway 2부](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-02/)에 잘 정리돼 있습니다. 이 글은 그 앞단의 질문인 **"웹 검색이 왜, 언제 필요한가"**와, 지금은 얼마나 쉽게 붙일 수 있는지에 집중합니다.

---

## 1. WebFetch와 WebSearch는 다른 기능입니다

| 도구 | 하는 일 | 돌려주는 것 | Bedrock에서 |
| :--- | :--- | :--- | :--- |
| **WebSearch** | 키워드로 **어디에 있는지 찾음** | 결과 페이지의 제목과 URL 목록 (페이지 내용은 가져오지 않음) | ❌ |
| **WebFetch** | 주소를 아는 페이지의 **내용을 읽음** | 페이지에 대한 질문의 답 (별도 모델 호출이 페이지를 읽고 답함) | ✅ |

도서관에 비유하면 WebSearch는 사서에게 "이런 내용의 책이 어디 있나요?"라고 묻는 것이고, WebFetch는 책 번호를 알고 서가에 가서 직접 펼쳐 보는 것입니다. 둘은 경쟁 관계가 아니라 짝입니다. Claude Code는 보통 **WebSearch로 찾고 WebFetch로 읽습니다.**

> "WebSearch runs a query against Anthropic's web search backend and returns result titles and URLs. It doesn't fetch the result pages. To read a page Claude finds in search results, it follows up with WebFetch."
> "WebSearch isn't available on Amazon Bedrock."
> — [Claude Code Tools reference](https://code.claude.com/docs/en/tools-reference.md)

---

## 2. LLM은 URL을 "기억"하지 못합니다

검색이 없으면 WebFetch에 넘길 URL은 결국 **모델의 기억**에서 나옵니다. 그런데 LLM은 URL을 주소록처럼 저장하고 있는 게 아닙니다. 학습 데이터에서 본 패턴을 바탕으로 **그럴듯한 URL을 다시 만들어 내는** 것에 가깝습니다. 그래서 다음 종류의 URL은 구조적으로 알 수 없거나 틀리기 쉽습니다.

| 모르는 URL | 모르는 이유 | 예 |
| :--- | :--- | :--- |
| **학습 이후에 생긴 페이지** | 학습 데이터 수집 시점(knowledge cutoff) 이후의 페이지는 본 적이 없습니다 | 새 릴리스 노트, 새 블로그 글, 새로 나온 서비스 문서 |
| **예측할 수 없는 식별자가 들어간 URL** | 번호나 해시는 패턴으로 추측할 수 없습니다 | GitHub 이슈 번호, 보안 권고 ID(`GHSA-xxxx-xxxx-xxxx`), CVE 번호, 블로그 글 슬러그 |
| **구조가 바뀐 문서** | 문서 사이트를 개편하면 경로가 바뀌는데, 모델은 예전 경로를 기억합니다 | 문서 개편, 제품 이름 변경, 버전별 경로 |
| **자주 언급되지 않는 페이지** | 학습 데이터에 적게 나온 URL일수록 정확히 재현하기 어렵습니다 | 특정 기능의 세부 페이지, 작은 오픈소스 프로젝트의 문서 경로 |

### 검색이 없으면 생기는 문제

* **그럴듯하지만 존재하지 않는 URL.** 모델이 패턴으로 URL을 만들어 열고, 404를 받습니다. 운이 나쁘면 404가 아니라 **비슷한 다른 페이지**가 열리고, 모델이 그 내용을 근거로 답합니다.
* **오래된 정보를 최신처럼 답함.** 예전 경로의 페이지가 아직 살아 있으면 구버전 문서를 읽고 답합니다. 사용자는 이것이 최신 정보라고 믿기 쉽습니다.
* **"없다"는 잘못된 결론.** 학습 이후에 나온 기능은 모델이 존재 자체를 모르기 때문에, 찾지 못하면 "그런 기능은 없습니다"라고 답할 수 있습니다.
* **사용자가 URL을 직접 찾아 줘야 함.** 결국 사람이 브라우저에서 검색해 링크를 붙여 넣는 수작업이 생깁니다.

이 글을 준비하면서도 실제로 겪었습니다. 한 오픈소스 exporter의 문서 경로를 기억에 의존해 적었더니 존재하지 않는 경로였고, 결국 저장소 루트 링크로 바꿔야 했습니다. 이 레포의 다른 문서에서는 잘려서 깨진 URL 여러 개를 공식 문서를 찾아 다시 복원해야 했습니다.

---

## 3. WebFetch만 있을 때의 약점

Bedrock 환경은 **책 번호를 외우고 있어야만 책을 찾을 수 있는 도서관**입니다. 구체적으로는 이런 한계가 있습니다. 모두 [Claude Code 문서](https://code.claude.com/docs/en/tools-reference.md)의 WebFetch 동작 설명에 근거합니다.

| 약점 | 내용 | 실제로 생기는 일 |
| :--- | :--- | :--- |
| **URL을 알아야 함** | WebFetch의 입력은 URL입니다. 검색이 없으면 URL은 사용자가 주거나 모델이 기억에서 떠올려야 합니다 | 모델이 학습 시점의 URL을 추측해 404가 나거나, 구버전 문서를 엽니다 |
| **페이지 전체가 아니라 답만 받음** | "For most pages, Claude doesn't see the full text." 별도 모델이 페이지를 읽고 질문에 답합니다 | 질문하지 않은 내용은 빠집니다. 페이지를 여러 개 열어 비교하는 작업이 비효율적입니다 |
| **긴 페이지는 앞부분만** | WebFetch는 처음 100,000자를 읽습니다 | 긴 릴리스 노트나 변경 이력의 뒷부분을 놓칠 수 있습니다 |
| **다른 호스트로의 리다이렉트에서 멈춤** | 호스트가 바뀌는 리다이렉트는 새 URL만 돌려주고 내용은 주지 않습니다 | 한 단계가 더 필요합니다 |
| **사이트 자체 검색에 의존** | 검색 엔진이 없으니 사이트 내부 검색 페이지를 열어야 하는데, 이게 안 되는 사이트가 많습니다 | 목록 페이지를 한 장씩 넘기는 "크롤링"이 됩니다 |

### 실제로 겪은 일

이 글을 준비하면서 WebSearch 없이 Claude Code로 자료를 조사했습니다. 그때 실제로 겪은 일입니다.

* **AWS 한국어 블로그에서 관련 글 찾기.** 블로그의 검색 파라미터(`?s=`)가 무시돼서, 목록 페이지 60개를 차례로 열어 제목을 훑어야 했습니다. 웹 검색이 있었다면 검색 한 번이면 끝날 일입니다.
* **"이 기능은 몇 버전부터 들어왔나?"** LiteLLM에 AgentCore 검색 provider가 들어온 버전을 확인하면서, 처음에는 관련 기능(`websearch_interception`)이 처음 생긴 v1.81.0을 그대로 적었습니다. 실제로 AgentCore provider가 정식 포함된 것은 v1.99.0이었습니다. 릴리스 노트를 하나씩 열어 보는 방식으로는 이런 실수를 하기 쉽습니다.

`【실측 필요】` 같은 질문을 WebFetch만 있는 환경과 WebSearch가 있는 환경에서 각각 실행해 비교합니다. 예: "LiteLLM의 최신 Critical 보안 권고와 패치 버전을 알려줘". 비교 항목은 성공 여부, 도구 호출 횟수, 걸린 시간, 답의 정확성입니다.

---

## 4. 웹 검색이 빛나는 유스케이스

공통점은 하나입니다. **답이 있는 URL을 미리 알 수 없고, 정보가 모델의 학습 시점 이후에 바뀌었을 가능성이 높은 경우**입니다.

| 유스케이스 | 예시 질문 | WebFetch만으로 어려운 이유 |
| :--- | :--- | :--- |
| **최신 버전과 breaking change** | "Karpenter 최신 버전에서 바뀐 API는?" | 학습 이후 릴리스는 모델이 존재 자체를 모릅니다 |
| **에러 메시지 해결** | 로그의 에러 문구를 그대로 붙여 넣고 "이거 어떻게 고쳐?" | 해결책이 어느 GitHub 이슈, 어느 포럼 글에 있는지 알 수 없습니다 |
| **보안 권고와 CVE** | "우리가 쓰는 LiteLLM 버전에 알려진 취약점이 있나?" | 권고는 매일 새로 나오고, 어디에 올라올지 모릅니다 |
| **클라우드 서비스의 리전과 요금** | "이 기능이 서울 리전에서 되나? 지금 요금은?" | 자주 바뀌고, 문서 여러 곳에 흩어져 있습니다 |
| **여러 출처 비교** | "A 도구와 B 도구를 비교한 벤치마크 있어?" | 출처 자체를 찾아야 합니다 |
| **사례 조사** | "이 구성을 실제로 운영한 국내 사례가 있나?" | 이 글을 준비할 때 겪은 블로그 검색 문제가 바로 이 경우입니다 |

### 반대로 WebFetch로 충분한 경우

웹 검색이 만능은 아닙니다. 다음 경우에는 WebFetch만으로도 충분합니다.

* 사내 위키나 프로젝트 문서처럼 **URL이 정해져 있는** 경우
* 공식 문서의 특정 페이지를 사용자가 직접 알려 주는 경우
* 사이트가 `llms.txt` 같은 문서 색인을 제공해 그것만 읽으면 되는 경우

따라서 "웹 검색을 반드시 붙여야 한다"기보다는, **위 유스케이스가 많은 팀이라면 붙였을 때 체감 효과가 크다**고 보는 게 정확합니다.

---

## 5. AgentCore Web Search로 쉽게 붙이기

### 구조

Claude Code는 웹 검색이 필요하면 `web_search` 서버 툴을 요청에 담아 보냅니다. Bedrock은 이 툴 타입을 지원하지 않습니다. 그래서 **LiteLLM이 이 요청을 가로채 AgentCore Web Search로 검색을 대신 실행하고, 결과를 모델에 돌려줍니다.**

```
Claude Code ──> LiteLLM (websearch_interception)
                   ├─ 모델 호출 ──────────────> Amazon Bedrock (Claude)
                   └─ 검색 실행 ──(SigV4)──> AgentCore Gateway (MCP) ──> Web Search Tool
```

**Claude Code 쪽은 아무것도 바꾸지 않습니다.** 사용자는 평소처럼 쓰면 되고, 검색이 필요한 순간 Claude가 알아서 검색합니다.

### 예전에는 개발해야 했고, 지금은 설정이면 됩니다

GS리테일은 이 가로채기를 LiteLLM 훅으로 직접 개발했습니다. 지금은 LiteLLM에 같은 기능이 내장돼 있습니다([GitHub Releases](https://github.com/BerriAI/litellm/releases)).

| 시점 | LiteLLM | 변화 |
| :--- | :--- | :--- |
| 2026-01 | v1.81.0 | `websearch_interception` 훅 추가 |
| 2026-08 | v1.97.0 | 가로챈 검색 비용을 **호출한 키에 청구**하도록 수정 |
| 2026-09 | **v1.99.0** | **AgentCore 웹 검색 provider 정식 포함** |

### 설정 3단계

> 전체 명령어는 [AgentCore Web Search 연동 가이드](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/claude/agentcore-websearch.md)에 있습니다.

**① Gateway 서비스 역할.** Gateway가 Web Search를 호출할 때 쓰는 역할입니다. `InvokeWebSearch`의 리소스는 내 계정이 아니라 **AWS 소유 ARN**이라는 점에 주의합니다([문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-add-target-api-target-config.html)).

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

**② Gateway(IAM 인증)와 Web Search 타깃 생성.** CloudShell에서 실행합니다.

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

**③ LiteLLM 설정.**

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

AWS 키를 넣지 않으면 LiteLLM이 기본 자격 증명 체인(EC2 인스턴스 역할 등)으로 SigV4 서명합니다([LiteLLM 문서](https://docs.litellm.ai/docs/search/agentcore)).

`【실측 필요】` Claude Code 화면에서 검색이 실행되고 결과와 출처가 표시되는 스크린샷

### 팁: EC2 역할을 수정할 수 없다면

엔터프라이즈 환경에서는 LiteLLM이 쓰는 EC2 역할이 중앙에서 관리돼 `InvokeGateway` 권한을 추가할 수 없는 경우가 많습니다. 이때는 **권한을 Gateway 쪽에 붙입니다.** AgentCore Gateway는 리소스 기반 정책을 지원하고, IAM 정책에 권한이 없어도 리소스 정책이 허용하면 호출이 허용됩니다([문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/resource-based-policies.html)).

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

EC2 역할도, Bedrock 호출 경로도 바뀌지 않고, 장기 액세스 키도 필요 없습니다. 단, 조직 SCP나 명시적 Deny가 있으면 이 방법으로도 허용되지 않습니다.

`【실측 필요】` 리소스 정책을 붙이기 전(AccessDenied)과 후(성공)의 호출 결과 비교

### 미리 알아 둘 함정

| 함정 | 내용 |
| :--- | :--- |
| **LiteLLM 버전** | `search_provider: agentcore`는 **v1.99.0부터**입니다. 또한 Critical 보안 권고(GHSA-pr9m-xfj5-j534, GHSA-6g5v-v6mm-qqfv)가 있으니 **v1.108.35(LTS), v1.112.9, v1.113.7, v1.114.1 이상 패치 버전 또는 v1.115.x**를 사용하세요 |
| **콘솔에서는 IAM 인증 Gateway를 만들 수 없음** | 콘솔의 Inbound Auth 선택지는 Cognito와 기존 IdP(JWT)뿐입니다. CLI(CloudShell)로 만듭니다 |
| **서울 리전 미지원** | Web Search 지원 리전은 `us-east-1`, `us-east-2`, `us-west-2`, `eu-central-1`, `eu-west-1`, `ap-southeast-1`, `ap-southeast-2`, `ap-northeast-1`, `us-gov-west-1`입니다([문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-target-connector-web-search-tool.html)). Bedrock 모델 리전과 같을 필요는 없습니다 |
| **질의 제한** | 질의 1회 최대 200자, 결과 1~25개(기본 10개)입니다 |
| **Claude Apps Gateway와는 함께 쓸 수 없음** | Claude Apps Gateway 세션에서는 CLI가 업스트림 provider를 알 수 없어 **WebSearch 툴 자체를 끕니다**([문서](https://code.claude.com/docs/en/claude-apps-gateway.md): "disables WebSearch on gateway sessions", [AWS 블로그](https://aws.amazon.com/ko/blogs/tech/claude-apps-gateway-with-aws/)). Claude Code가 `web_search` 요청을 보내지 않으므로 가로챌 것도 없습니다. 이 글의 방식은 LiteLLM 같은 범용 LLM 게이트웨이(`ANTHROPIC_BASE_URL`)에 해당합니다 |

---

## 6. 웹 검색을 잘 쓰는 프롬프트 팁과 설정

웹 검색을 붙여도 **언제 검색할지는 모델이 판단합니다.** 모델이 "이미 안다"고 판단하면 검색하지 않고 기억으로 답합니다. 아래 팁은 검색을 확실히 쓰게 하고, 결과를 믿을 수 있게 만드는 방법입니다.

### 질문할 때

| 팁 | 나쁜 예 | 좋은 예 |
| :--- | :--- | :--- |
| **검색하라고 명시하기** | "Karpenter 최신 버전 알려줘" | "**웹 검색해서** Karpenter 최신 릴리스 버전과 날짜를 알려줘" |
| **기준 시점 밝히기** | "AgentCore 요금이 어떻게 돼?" | "**2026년 12월 기준** AgentCore Web Search 요금을 공식 요금 페이지에서 확인해 줘" |
| **출처와 날짜 요구하기** | "이 버전에 취약점 있어?" | "LiteLLM v1.99.0에 알려진 보안 권고가 있는지 찾아보고, **권고 ID와 링크, 공개 날짜**를 같이 알려줘" |
| **검색 결과만 믿지 말고 원문 읽게 하기** | "검색해서 알려줘" | "검색으로 찾은 뒤 **공식 문서 페이지를 직접 열어** 확인한 내용만 알려줘" |
| **찾을 곳 좁히기** | "이 설정 방법 찾아줘" | "**AWS 공식 문서와 GitHub 이슈**에서 찾아줘. 개인 블로그는 참고만 해" |
| **에러는 핵심 줄만** | 로그 200줄 통째로 붙여 넣기 | 에러 메시지의 **핵심 한 줄과 사용 버전**만 주고 "이 에러로 GitHub 이슈를 검색해 줘" |
| **모르면 모른다고 하게 하기** | — | "찾지 못하면 **추측하지 말고 못 찾았다고** 말해 줘" |

* "찾을 곳 좁히기"는 모델이 검색어와 결과를 고르는 데 도움을 줄 뿐, **검색 범위를 강제하지는 않습니다.** Claude Code의 WebSearch에는 `allowed_domains`/`blocked_domains` 옵션이 있지만, 게이트웨이에서 AgentCore로 가로챌 때 이 옵션이 전달되는지는 확인이 필요합니다. 범위를 강제하려면 AgentCore 타깃의 도메인 include/exclude 설정을 씁니다.
* AgentCore는 질의 1회를 **최대 200자**로 제한합니다. 검색어는 모델이 만들지만, 긴 로그를 그대로 주면 핵심이 빠진 검색어가 나올 수 있습니다.
* 검색 질의에는 질문 내용이 담깁니다. **고객 정보, 내부 호스트명, 키 같은 민감 정보는 질문에 넣지 않습니다.**

`【실측 필요】` "검색하라고 명시하기" 유무에 따라 실제로 검색이 실행되는 비율 비교

### URL을 이미 알 때는 검색하지 않게 하기

검색은 건당 비용이 들고 응답도 느려집니다. 주소를 안다면 이렇게 말하는 게 낫습니다.

> "검색하지 말고 `https://docs.aws.amazon.com/...` 페이지만 읽고 답해 줘"

### 설정으로 심기: CLAUDE.md, settings.json, 관리형 설정

매번 프롬프트에 쓰기 번거롭다면 설정 파일에 넣어 둡니다. 역할이 다른 세 가지를 함께 씁니다.

| 무엇을 | 어디에 | 성격 |
| :--- | :--- | :--- |
| 검색 습관 (언제 검색하고, 출처를 어떻게 적을지) | `CLAUDE.md` | **지침.** 모델이 읽고 따르지만 강제는 아님 |
| 검색과 fetch 허용 여부, 도메인 차단 | `settings.json`의 `permissions` | **강제.** 클라이언트가 막음 |
| 위 두 가지를 전사에 일괄 적용 | 관리형 설정 (`managed-settings.json`, 관리형 `CLAUDE.md`) | 사용자가 끌 수 없음 |

출처: [Claude Code Memory](https://code.claude.com/docs/en/memory.md), [Tools reference](https://code.claude.com/docs/en/tools-reference.md)

#### ① CLAUDE.md: 검색 습관 심기

Claude Code는 세션을 시작할 때 `CLAUDE.md`를 읽습니다. 넣는 위치에 따라 적용 범위가 다릅니다.

| 위치 | 적용 범위 |
| :--- | :--- |
| `./CLAUDE.md` 또는 `./.claude/CLAUDE.md` | 이 프로젝트. git으로 팀과 공유 |
| `~/.claude/CLAUDE.md` | 나의 모든 프로젝트 |
| `./CLAUDE.local.md` | 나만, 이 프로젝트만 (`.gitignore`에 추가) |
| 관리형: macOS `/Library/Application Support/ClaudeCode/CLAUDE.md`, Linux `/etc/claude-code/CLAUDE.md` | 그 머신의 모든 사용자. 사용자가 제외할 수 없음 |

```markdown
## 웹 검색 규칙
- 버전, 요금, 리전 지원, 보안 권고처럼 자주 바뀌는 정보는 기억으로 답하지 말고 웹 검색으로 확인한다.
- URL은 기억으로 만들지 않는다. 검색 결과나 사용자가 준 링크만 사용한다.
- 검색으로 찾은 페이지는 직접 열어 확인한 뒤에 인용한다.
- 답변에는 근거가 된 페이지의 URL과 확인한 날짜를 함께 적는다.
- 공식 문서와 커뮤니티 글이 다르면 공식 문서를 우선하고, 차이를 알려 준다.
- 찾지 못하면 추측하지 말고 찾지 못했다고 말한다.
- 고객 정보, 내부 호스트명, 키는 검색어에 넣지 않는다.
```

#### ② settings.json: 권한으로 허용하고 막기

`CLAUDE.md`는 지침일 뿐이라 반드시 지켜진다는 보장이 없습니다. 꼭 막아야 하는 것은 권한 규칙으로 정합니다. 프로젝트의 `.claude/settings.json`에 넣으면 팀과 공유됩니다.

```json
{
  "permissions": {
    "allow": [
      "WebSearch",
      "WebFetch(domain:docs.aws.amazon.com)",
      "WebFetch(domain:github.com)",
      "WebFetch(domain:docs.litellm.ai)"
    ],
    "deny": [
      "WebFetch(domain:pastebin.com)"
    ]
  }
}
```

* `WebSearch`는 도메인 지정 없이 **도구 전체를 허용하거나 막는 형태만** 지원합니다.
* `WebFetch`는 `WebFetch(domain:example.com)`, `WebFetch(domain:*.example.com)`처럼 도메인 단위로 허용, 확인 요청(`ask`), 차단(`deny`)할 수 있습니다.
* **검색 결과의 도메인을 제한하는 것**은 이 권한 규칙이 아니라 AgentCore 타깃의 도메인 include/exclude 설정으로 합니다. 권한 규칙은 검색 후에 페이지를 여는 WebFetch 단계에 적용됩니다.

#### ③ 관리형 설정: 전사에 강제하기

위 권한 규칙을 관리형 설정(`managed-settings.json`)에 넣으면 사용자가 끌 수 없는 전사 정책이 됩니다. 문서도 관리형 `CLAUDE.md`는 **지침용**으로 쓰고, 실제 강제는 관리형 설정의 `permissions.deny`로 하라고 권합니다. `claudeMd` 키를 쓰면 관리형 `CLAUDE.md` 내용을 `managed-settings.json` 안에 직접 넣을 수도 있습니다.

#### 참고: Claude Code의 세션당 검색 한도

Claude Code는 대화형 세션 하나에서 WebSearch를 **200회까지** 호출합니다. 리서치처럼 검색을 많이 하는 작업에서 한도에 걸리면 환경변수 `CLAUDE_CODE_MAX_WEB_SEARCHES_PER_SESSION`(예: `500`)으로 올릴 수 있고, `/clear`로 새 대화를 시작해도 초기화됩니다.

`【실측 필요】` LiteLLM이 가로채는 구성에서도 이 한도가 적용되는지 확인

---

## 7. 외부 유료 검색 API와 비교

웹 검색을 붙이는 방법이 AgentCore만 있는 것은 아닙니다. LiteLLM의 `search_provider`는 `tavily`, `brave`, `exa_ai`, `perplexity`, `serper`, `google_pse` 등 20개가 넘는 검색 서비스를 지원합니다([LiteLLM Search](https://docs.litellm.ai/docs/search)). 그래서 같은 `websearch_interception` 구조에서 provider만 바꿔 끼울 수 있습니다. 대표적인 외부 API와 비교하면 다음과 같습니다.

| 항목 | **AgentCore Web Search** | Tavily | Brave Search API | (참고) Claude API 웹 검색 |
| :--- | :--- | :--- | :--- | :--- |
| 무료량 | **월 5,000건** | 월 1,000 크레딧 | 월 $5 크레딧 (약 1,000건) | 없음 |
| 유료 단가 | 1,000건당 $7 | 크레딧당 $0.008 (PAYG), Project 플랜 월 $30 / 4,000 크레딧 | 1,000건당 $5 | 1,000건당 $10 + 토큰 |
| 인증 | **IAM (SigV4)**, 장기 키 없음 | API 키 | API 키 | Anthropic API 키 |
| 청구 | **AWS 청구서에 통합** | 별도 업체 결제 | 별도 업체 결제 (선불 크레딧) | Anthropic 결제 |
| 질의가 가는 곳 | **AWS 안에서 처리** ("Queries never leave AWS") | Tavily 인프라 | Brave 인프라 (Brave는 아키텍처 수준의 ZDR을 내세움) | Anthropic 인프라 |
| 접근 통제 | IAM 정책, 리소스 정책, SCP, CloudTrail | 키 관리 | 키 관리 | 조직 설정 |
| Bedrock 환경에서 | ✅ (LiteLLM 경유) | ✅ (LiteLLM 경유) | ✅ (LiteLLM 경유) | ❌ |

출처: [AgentCore 요금](https://aws.amazon.com/bedrock/agentcore/pricing/), [Tavily Pricing](https://www.tavily.com/pricing), [Brave Search API](https://brave.com/search/api/), [Anthropic Web search tool](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool) (2026-12 확인)

* Tavily는 고급 검색처럼 무거운 요청에 크레딧을 더 씁니다("More advanced or higher-volume requests use more credits"). 따라서 1크레딧이 곧 1건은 아닙니다.
* **단가만 보면** Brave가 가장 싸고, AgentCore는 무료량이 가장 큽니다. 월 5,000건 이하라면 AgentCore는 사실상 무료입니다. 다만 이 무료량은 같은 AWS Organization 전체가 함께 씁니다.

### 어떤 경우에 무엇을 고를까

| 상황 | 추천 |
| :--- | :--- |
| 이미 Bedrock을 쓰고 있고, **새 외부 업체 계약이나 데이터 반출 심사를 피하고 싶다** | **AgentCore** — 인증, 청구, 감사가 모두 AWS 안에서 끝납니다 |
| 장기 API 키를 따로 관리하고 싶지 않다 | **AgentCore** — EC2 역할과 리소스 정책으로 끝납니다 |
| 검색량이 아주 많고 **단가가 가장 중요하다** | Brave 등 외부 API를 검토하되, 보안 심사 비용까지 함께 따집니다 |
| 검색 결과를 요약하거나 본문까지 추출해 주는 등 **검색 품질과 부가 기능**이 중요하다 | Tavily, Exa 등 AI 에이전트용 검색 API를 실제 질문으로 비교해 봅니다 |
| AgentCore Web Search를 지원하지 않는 리전만 쓸 수 있다 | 외부 API |

`【실측 필요】` 같은 질문 세트(2~4장의 유스케이스)로 AgentCore, Tavily, Brave의 결과 품질과 지연 시간을 비교합니다.

### 비용 참고

| 항목 | 요금 |
| :--- | :--- |
| AgentCore Web Search | 월 5,000건 무료, 이후 1,000건당 $7 |
| Gateway 호출 (InvokeTool) | 1,000건당 $0.005 |

* 무료량은 상용 리전 전체와 **같은 AWS Organization의 계정끼리 공유**됩니다. 매월 1일(UTC)에 초기화되며 이월되지 않습니다.
* 무료량을 넘겨도 차단되지 않고 계속 과금되므로 AWS Budgets 알림을 설정해 두는 것을 권장합니다.
* 보안 측면에서는 검색 질의가 서드파티 검색 엔진으로 나가지 않고 AWS 안에서 처리된다는 점이 장점입니다. 자세한 보안 경계 논의는 GS리테일 2부를 참고하세요.
* 검색 결과를 사용자에게 보여 줄 때는 이용 약관상 **출처와 링크를 함께 표시**해야 합니다.

`【실측 필요】` 검색 1회당 추가되는 입력 토큰량과 지연 시간

---

## 8. 정리

* **WebFetch는 "읽기", WebSearch는 "찾기"입니다.** Bedrock의 Claude Code에는 찾기가 없어서, URL을 모르는 질문에 약합니다.
* LLM은 URL을 기억하는 게 아니라 **그럴듯하게 만들어 냅니다.** 학습 이후의 페이지, 예측할 수 없는 번호가 들어간 페이지, 구조가 바뀐 문서는 검색 없이는 찾기 어렵습니다.
* 최신 버전, 에러 해결, 보안 권고, 리전과 요금, 사례 조사처럼 **답의 위치를 모르고 정보가 자주 바뀌는 작업**에서 웹 검색의 효과가 큽니다. URL이 정해진 문서만 본다면 WebFetch로 충분합니다.
* LiteLLM v1.99.0 이상과 AgentCore Web Search를 쓰면 **코드 개발 없이 설정만으로** 웹 검색을 붙일 수 있고, Claude Code 쪽은 바꿀 것이 없습니다.
* EC2 역할을 수정할 수 없다면 Gateway 리소스 기반 정책을 쓰면 됩니다.
* 검색 여부는 모델이 판단합니다. **"검색해서", "기준 시점", "출처와 링크"**를 프롬프트에 넣고, 검색 습관은 `CLAUDE.md`에, 꼭 막아야 할 것은 `settings.json` 권한 규칙에 넣습니다.
* 외부 검색 API가 단가는 더 쌀 수 있지만, **AWS 안에서 인증, 청구, 감사, 데이터 경로가 끝난다**는 점이 엔터프라이즈 환경에서 AgentCore를 고르는 주된 이유입니다.

### 참고 자료

* [GS리테일의 전사 AI Gateway 구축 사례 – 2부: 실사용을 견디는 운영과 거버넌스](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-02/) ([1부](https://aws.amazon.com/ko/blogs/tech/gsretail-aigateway-01/))
  > **요약:** GS리테일은 Claude Code와 Cowork가 보내는 `web_search` 서버 툴을 Bedrock이 지원하지 않아 HTTP 400이 나는 문제를, 데이터가 AWS 밖으로 나가지 않는 AgentCore Web Search로 해결했습니다. 클라이언트에 MCP를 직접 등록하는 **Client Side** 방식과, 게이트웨이가 요청을 가로채는 **Server Side** 방식을 비교한 뒤 Server Side를 선택했습니다. 구현은 LiteLLM의 `async_pre_call_hook`을 직접 개발한 것입니다. 이 훅은 native `web_search`를 커스텀 함수 툴로 바꾸고, 모델이 `tool_use`를 내면 AgentCore를 SigV4로 호출해 결과를 `tool_result`로 주입하는 루프를 돕니다. 최종 답변은 SSE 유사 스트리밍으로 돌려줍니다. Server Side를 고른 이유는 클라이언트 설정 변경이 필요 없고, 검색 횟수와 비용을 Virtual Key 단위로 집계할 수 있으며, 대화 한 건의 총비용을 하나로 묶을 수 있기 때문입니다. 보안 측면에서는 검색 쿼리가 외부 검색 API로 나가는 경로를 없애고, 필요하면 도메인 include/exclude 필터를 쓸 수 있다는 점을 들었습니다.
* [AgentCore Web Search 연동 가이드 (전체 명령어)](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/claude/agentcore-websearch.md)
* [Claude Code Tools reference](https://code.claude.com/docs/en/tools-reference.md)
* [AgentCore Web Search Tool](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-target-connector-web-search-tool.html)
* [AgentCore 리소스 기반 정책](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/resource-based-policies.html)
* [LiteLLM AgentCore search](https://docs.litellm.ai/docs/search/agentcore)

---

### 게시 전 체크리스트

- [ ] WebFetch만 있을 때와 WebSearch가 있을 때의 비교 실측 (2장)
- [ ] 실제 환경에서 리소스 정책만으로 EC2 역할의 Gateway 호출 성공 확인
- [ ] LiteLLM 프록시 `config.yaml`의 `search_tools` 설정이 실제로 동작하는지 확인 (공식 문서 예시는 SDK 호출 위주)
- [ ] Claude Code 화면 캡처: 검색 결과와 출처 표시
- [ ] 지연 시간, 토큰 증가량 측정
- [ ] 다른 AWS 한국어 블로그에 웹 검색 유스케이스를 다룬 글이 새로 나왔는지 확인
- [ ] 프롬프트에 "검색해서"를 넣었을 때와 뺐을 때 검색 실행 여부 비교, `allowed_domains`가 LiteLLM 가로채기에서 전달되는지 확인 (6장)
- [ ] 세션당 검색 한도(200회)가 LiteLLM 가로채기 구성에서도 적용되는지 확인
- [ ] 게시 시점에 LiteLLM 최신 버전과 보안 권고 재확인
