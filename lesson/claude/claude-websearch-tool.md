## Claude Code WebSearch 사용 설정 (LiteLLM + Bedrock) ##

Claude Code 의 WebSearch 는 Anthropic API 서버에서 검색을 실행하는 server tool 입니다. Bedrock 은 이 tool 을 지원하지 않으므로, LiteLLM 이 요청을 그대로 넘기면 오류가 납니다.
LiteLLM 의 `websearch_interception` 을 켜면 LiteLLM 이 WebSearch 요청을 가로채 별도 검색 엔진으로 검색하고 결과를 모델에 넘겨 줍니다. ([LiteLLM 문서](https://docs.litellm.ai/docs/tutorials/claude_code_websearch))

> [!NOTE]
> Bash, Read, Edit 같은 다른 tool 은 로컬 PC 에서 실행되므로 이 설정과 관계없습니다.
> LiteLLM v1.81.0 이상이 필요합니다. (방법 2 AgentCore는 v1.99.0 이상)

#### 방법 1: DuckDuckGo (API 키 불필요)

`~/litellm/config.yaml`

```yaml
model_list:
  - model_name: claude-opus-5-5
    litellm_params:
      model: bedrock/us.anthropic.claude-opus-5-5
      aws_region_name: us-east-1

litellm_settings:
  callbacks: ["websearch_interception"]
  websearch_interception_params:
    enabled_providers: ["bedrock"]
    search_tool_name: ddg-search

search_tools:
  - search_tool_name: ddg-search
    litellm_params:
      search_provider: duckduckgo

general_settings:
  master_key: os.environ/LITELLM_MASTER_KEY
```

#### 방법 2: Bedrock AgentCore Web Search (AWS 내부 처리)

검색 트래픽이 AWS 밖으로 나가지 않고 EC2 IAM 역할로 인증합니다. 비용은 매월 5,000건 무료, 이후 1,000건당 $7 이며, Gateway 호출 요금(1,000건당 $0.005)과 함께 AWS 요금으로 청구됩니다.

사전 준비:
1. `web-search` connector target 이 있는 Gateway 를 CLI(`aws bedrock-agentcore-control create-gateway --authorizer-type AWS_IAM`)로 생성하고 MCP endpoint URL 복사. 콘솔에는 IAM 인증 선택지가 없습니다. ([상세 절차](agentcore-websearch.md))
2. EC2 IAM 역할에 Gateway 호출 권한(`bedrock-agentcore:InvokeGateway`) 추가 ([AgentCore 문서](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-add-target-api-target-config.html#gateway-add-target-api-connector-web-search))

`~/litellm/config.yaml` 의 `litellm_settings`, `search_tools` 를 다음으로 바꿉니다.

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

> 그 밖에 Tavily, Brave, Perplexity 등도 사용할 수 있습니다. API 키는 `~/litellm/.env` 에 넣고 `api_key: os.environ/TAVILY_API_KEY` 처럼 참조합니다.

#### 적용

```
sudo docker restart litellm-proxy
sudo docker logs --tail 30 litellm-proxy
```

로컬 PC 에서 Claude Code 를 다시 실행하고 웹 검색이 필요한 질문으로 확인합니다.

재시작 후에도 같은 오류가 나면 이미지가 오래된 것일 수 있습니다. 최신 이미지를 받은 뒤 컨테이너를 다시 만듭니다.

```
sudo docker pull ghcr.io/berriai/litellm:main-stable
sudo docker rm -f litellm-proxy
# 이후 컨테이너 실행 명령(docker run ...)을 다시 실행
```
