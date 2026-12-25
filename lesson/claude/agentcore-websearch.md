## Claude Code WebSearch - Bedrock AgentCore Web Search 연동 ##

LiteLLM 설정만으로는 동작하지 않습니다. AWS 에 AgentCore Gateway 를 먼저 만들어야 합니다.

```
Claude Code → LiteLLM (EC2) → AgentCore Gateway (MCP) → Web Search Tool
               EC2 IAM 역할로 SigV4 서명     Gateway 서비스 역할로 검색 호출
```

> [!NOTE]
> 1~3단계는 리소스를 만드는 작업이라 EC2 역할로는 권한이 부족합니다.
> AWS 콘솔 우측 상단의 **CloudShell** 에서 콘솔 로그인 권한으로 실행합니다.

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

출력의 `gatewayId` 와 `gatewayUrl` 을 복사해 둡니다.

> 옵션 이름이 맞지 않으면 `aws bedrock-agentcore-control create-gateway help` 로 확인하거나, AgentCore 콘솔 **Gateways → Create gateway** 에서 인증 방식을 IAM 으로 선택해 생성합니다.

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

#### 4. EC2 IAM 역할에 Gateway 호출 권한 추가

LiteLLM(EC2 역할)이 Gateway 를 호출하므로 호출하는 쪽에도 권한이 필요합니다. 기존 EC2 역할에 추가합니다.

```json
{
  "Effect": "Allow",
  "Action": "bedrock-agentcore:InvokeGateway",
  "Resource": "arn:aws:bedrock-agentcore:us-east-1:<계정ID>:gateway/<GATEWAY_ID>"
}
```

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

```
sudo docker restart litellm-proxy
sudo docker logs --tail 30 litellm-proxy
```

로컬 PC 에서 Claude Code 를 다시 실행하고 웹 검색이 필요한 질문으로 확인합니다.

#### 주의 사항

| 항목 | 내용 |
| :--- | :--- |
| 리전 | Web Search Tool 은 서울(`ap-northeast-2`) 미지원. `us-east-1`, `us-west-2`, `ap-northeast-1`(도쿄) 등에 Gateway 생성. EC2 가 서울에 있어도 무관 |
| 비용 | 매월 무료 검색량 제공 후 과금. AWS Budgets 에 zero-spend budget 을 만들어 알림 설정 권장 |
| 출처 표시 | 이용 약관상 검색 결과를 사용자에게 보여 줄 때 출처 링크를 함께 표시해야 함 |
| LiteLLM 버전 | v1.81.0 이상 필요 |
