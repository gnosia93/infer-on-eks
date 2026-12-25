## EC2 에 LiteLLM 설치하기 ##
#### 1. 도커 설치
```
sudo dnf update -y
sudo dnf install -y docker

sudo systemctl enable docker
sudo systemctl start docker

sudo usermod -aG docker $USER
```

#### 2. LiteLLM 설정 파일 생성
```
mkdir -p ~/litellm
cd ~/litellm

GENERATED_KEY="sk-$(openssl rand -hex 24)"
echo "LITELLM_MASTER_KEY=$GENERATED_KEY" > .env
chmod 600 .env
cat .env
```
```
# vi config.yaml

model_list:
  - model_name: claude-opus-5-5
    litellm_params:
      model: bedrock/us.anthropic.claude-opus-5-5
      aws_region_name: us-east-1
general_settings:
  master_key: os.environ/LITELLM_MASTER_KEY
```

#### 3. 파라미터 스토어 저장 (Optional)
```
aws ssm put-parameter \
  --name "/litellm/master_key" \
  --value "$GENERATED_KEY" \
  --type "SecureString" \
  --overwrite

unset GENERATED_KEY
```
> [!IMPORTANT]
> 사전 조건: EC2 인스턴스에 연결된 IAM 역할(Role)에 ssm:PutParameter 및 ssm:GetParameter 권한이 있어야 합니다.
> LiteLLM 이 Bedrock 을 호출하려면 같은 역할에 bedrock:InvokeModel, bedrock:InvokeModelWithResponseStream 권한도 있어야 합니다.


#### 4. 컨테이너 실행 (--restart always 적용)
```
sudo docker run -d \
  --name litellm-proxy \
  --restart always \
  -p 127.0.0.1:4000:4000 \
  -v ~/litellm/config.yaml:/app/config.yaml \
  --env-file ~/litellm/.env \
  ghcr.io/berriai/litellm:main-latest \
  --config /app/config.yaml --port 4000
```
> [!TIP]
> LiteLLM 설정 Update
> ```
> vi ~/litellm/config.yaml
> sudo docker restart litellm-proxy
> 
> sudo docker exec litellm-proxy cat /app/config.yaml
> sudo docker logs --tail 30 litellm-proxy
> docker ps
> 
> source ~/litellm/.env
> curl -s http://127.0.0.1:4000/v1/models -H "Authorization: Bearer $LITELLM_MASTER_KEY"
> ```

#### 5. LLM 테스트
```
source ~/litellm/.env && curl -X POST http://localhost:4000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -d '{
    "model": "claude-opus-5-5",
    "messages": [{"role": "user", "content": "안녕?"}]
  }'
```

## 로컬 PC ##
* ssh 설정
```
Host llm-proxy
  Hostname <EC2 퍼블릭 IP>
  User ec2-user
  IdentityFile ~/.ssh/ec2_key
  ServerAliveInterval 60
Host lite-llm
    HostName <EC2 퍼블릭 IP>
    User ec2-user
    IdentityFile ~/.ssh/ec2_key
    IdentitiesOnly yes
    LocalForward 4000 127.0.0.1:4000
    ServerAliveInterval 60
    ServerAliveCountMax 3
    ExitOnForwardFailure yes
```

* 터널링 
```
ssh llm-proxy           # EC2 셸 접속 (LocalForward 가 없으므로 터널은 열리지 않음)
ssh -fN lite-llm        # 터널만 백그라운드로 열기
```
>[!TIP]
> lite-llm 포트포워딩 종료
> ```
> pkill -f "ssh -fN lite-llm"
> ```

## claude 연동 ##
* claude litellm 설정 - https://github.com/gnosia93/infer-on-eks/blob/main/lesson/claude-litellm.md
* web search tool - https://github.com/gnosia93/infer-on-eks/blob/main/lesson/claude/claude-websearch-tool.md
* agent core websearch - https://github.com/gnosia93/infer-on-eks/blob/main/lesson/claude/agentcore-websearch.md
