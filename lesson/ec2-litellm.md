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
ssh llm-proxy           # EC2 셸 접속 + 터널 (이 창에서 litellm 실행 가능)
ssh -fN lite-llm        # 터널만 백그라운드로 열기
```
>[!TIP]
> lite-llm 포트포워딩 종료
> ```
> pkill -f "ssh -fN lite-llm"
> ```


* claude 실행
 ~/.zshrc 파일 맨 아래에 아래 함수를 추가하고
```
claude() {
  local env_file="$HOME/litellm/.env"
  local port=4000
  local model="claude-opus-5-5"

  # 1. 마스터 키 읽기 (KEY=... 와 export KEY=... 둘 다 지원)
  if [[ ! -f "$env_file" ]]; then
    echo "에러: $env_file 파일이 없습니다." >&2
    return 1
  fi
  local master_key
  master_key=$(sed -nE 's/^(export[[:space:]]+)?LITELLM_MASTER_KEY=//p' "$env_file" | tail -n1 | tr -d "\"' \r")
  if [[ -z "$master_key" ]]; then
    echo "에러: $env_file 에 LITELLM_MASTER_KEY 값이 없습니다." >&2
    return 1
  fi

  # 2. 터널이 없으면 연결 (실패하면 중단)
  if ! nc -z 127.0.0.1 "$port" >/dev/null 2>&1; then
    echo "LiteLLM SSH 터널 연결 중..."
    if ! ssh -fN llm-proxy; then
      echo "에러: SSH 터널 연결 실패 (ssh llm-proxy 로 직접 확인)" >&2
      return 1
    fi
  fi

  # 3. EC2 의 LiteLLM 이 실제로 응답하는지 확인
  if ! curl -sf --max-time 5 "http://127.0.0.1:$port/health/liveliness" >/dev/null; then
    echo "에러: LiteLLM 응답 없음. EC2 에서 litellm 이 실행 중인지 확인하세요." >&2
    return 1
  fi

  # 4. 모든 모델 슬롯을 LiteLLM 의 claude-opus-5-5 로 지정해 실행
  ANTHROPIC_BASE_URL="http://127.0.0.1:$port" \
  ANTHROPIC_AUTH_TOKEN="$master_key" \
  ANTHROPIC_DEFAULT_OPUS_MODEL="$model" \
  ANTHROPIC_DEFAULT_SONNET_MODEL="$model" \
  ANTHROPIC_DEFAULT_HAIKU_MODEL="$model" \
  CLAUDE_CODE_SUBAGENT_MODEL="$model" \
  command claude --model "$model" "$@"
}
```

```
source ~/.zshrc
claude
```

### claude 설정 변경 ###
```
env | grep -E 'CLAUDE_CODE_USE_BEDROCK|AWS_'
grep -n -E 'CLAUDE_CODE_USE_BEDROCK|AWS_|awsAuthRefresh|awsCredentialExport' \
  ~/.claude/settings.json ~/.claude/settings.local.json .claude/settings*.json 2>/dev/null
grep -n -E 'CLAUDE_CODE_USE_BEDROCK|AWS_' ~/.zshrc ~/.zprofile ~/.zshenv 2>/dev/null
```
```
source ~/litellm/.env
ANTHROPIC_BASE_URL="http://127.0.0.1:4000" \
ANTHROPIC_AUTH_TOKEN="$LITELLM_MASTER_KEY" \
command claude --model claude-opus-5-5 -p "hi"


grep -n -E 'ANTHROPIC_|apiKeyHelper|forceLoginMethod|USE_BEDROCK|USE_VERTEX' \
  ~/.claude/settings.json ~/.claude/settings.local.json .claude/settings*.json 2>/dev/null


```


