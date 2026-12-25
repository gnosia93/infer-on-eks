## Claude Code 에서 LiteLLM 사용 설정 ##

Claude Code 의 로그인·설정 화면에는 LiteLLM 같은 LLM 게이트웨이 메뉴가 없습니다. 게이트웨이는 `~/.claude/settings.json` 의 환경 변수로 지정하고, 키는 `apiKeyHelper` 스크립트로 넘깁니다.

#### 1. 키를 출력하는 스크립트

마스터 키는 EC2 의 `~/litellm/.env` 에 있으므로 먼저 로컬 PC 로 복사합니다.

```
ssh llm-proxy 'cat ~/litellm/.env' > ~/.litellm.env
chmod 600 ~/.litellm.env
```

```
mkdir -p ~/.claude
cat > ~/.claude/litellm-key.sh <<'EOF'
#!/bin/sh
sed -nE 's/^(export[[:space:]]+)?LITELLM_MASTER_KEY=//p' "$HOME/.litellm.env" | tail -n1 | tr -d "\"' \r"
EOF
chmod 700 ~/.claude/litellm-key.sh
~/.claude/litellm-key.sh | cut -c1-6      # sk-xxx 앞부분이 나오면 정상
```

#### 2. `~/.claude/settings.json`

아래 명령은 파일을 새로 씁니다. 기존 파일이 있으면 백업해 두고, 필요한 기존 항목은 백업 파일을 보고 직접 합칩니다.

```
[ -f ~/.claude/settings.json ] && cp ~/.claude/settings.json ~/.claude/settings.json.bak
cat > ~/.claude/settings.json <<EOF
{
  "apiKeyHelper": "$HOME/.claude/litellm-key.sh",
  "model": "claude-opus-5-5",
  "env": {
    "ANTHROPIC_BASE_URL": "http://127.0.0.1:4000",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "claude-opus-5-5",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "claude-opus-5-5",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "claude-opus-5-5",
    "CLAUDE_CODE_SUBAGENT_MODEL": "claude-opus-5-5"
  }
}
EOF
python3 -m json.tool ~/.claude/settings.json > /dev/null && echo OK
```


> [!NOTE]
> 모델 이름 `claude-opus-5-5` 는 LiteLLM `config.yaml` 의 `model_name` 과 같아야 합니다.
> `CLAUDE_CODE_USE_BEDROCK`, `AWS_ACCESS_KEY_ID`, `AWS_PROFILE` 같은 Bedrock 직접 호출 설정이 남아 있으면 LiteLLM 을 거치지 않으므로 제거합니다.

#### 3. claude 실행 함수 (`~/.zshrc` 맨 아래)

```
claude() {
  if ! nc -z 127.0.0.1 4000 >/dev/null 2>&1; then
    echo "LiteLLM SSH 터널 연결 중..."
    ssh -fN lite-llm || { echo "에러: SSH 터널 연결 실패" >&2; return 1; }
  fi
  if ! curl -sf --max-time 5 http://127.0.0.1:4000/health/liveliness >/dev/null; then
    echo "에러: LiteLLM 응답 없음 (EC2: sudo docker logs litellm-proxy)" >&2
    return 1
  fi
  command claude "$@"
}
```

#### 4. 실행

새 터미널을 열고 실행합니다.

```
claude
```

Claude Code 안에서 `/status` 를 입력해 base URL 이 `http://127.0.0.1:4000` 인지 확인합니다.
