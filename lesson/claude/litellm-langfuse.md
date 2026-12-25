## LiteLLM - Langfuse 연동 (Langfuse 는 별도 EC2 에 셀프 호스팅) ##

LiteLLM 프록시를 거치는 모든 LLM 호출(Claude Code 포함)을 Langfuse 로 보내 트레이스·토큰·비용을 사용자(가상 키)·팀 단위로 확인합니다.

```
Claude Code ──> LiteLLM (EC2-A, :4000) ──> Amazon Bedrock
                    │
                    └─(OTLP/HTTP, 사설 IP :3000)──> Langfuse (EC2-B, Docker Compose)
                                                     web · worker · Postgres · ClickHouse · Redis · MinIO

로컬 PC ──(SSH 터널 :3000)──> Langfuse UI
```

* Langfuse 는 Langfuse 공식 [Docker Compose 배포](https://langfuse.com/self-hosting/deployment/docker-compose) 방식으로 설치합니다.
* LiteLLM 은 Langfuse v3/v4 에 권장되는 `langfuse_otel` 콜백(OpenTelemetry)을 사용합니다. ([LiteLLM Langfuse](https://docs.litellm.ai/docs/observability/langfuse_integration), [OpenTelemetry v2](https://docs.litellm.ai/docs/observability/opentelemetry_v2))

> [!WARNING]
> Docker Compose 배포는 공식 문서상 "로컬 사용과 단일 VM 소규모 배포용"입니다. 고가용성·수평 확장이 없고 백업도 직접 해야 합니다. 대규모·운영 환경은 Kubernetes(Helm) 배포를 검토합니다.

---

### 1. Langfuse 용 EC2 준비 ###

| 항목 | 값 |
| :--- | :--- |
| 인스턴스 | 최소 4 vCPU / 16 GiB / 디스크 100 GiB (공식 문서 예: `t3.xlarge`) |
| 서브넷 | LiteLLM EC2 와 같은 VPC (사설 IP 로 통신) |
| 보안 그룹 (인바운드) | `3000/tcp` ← LiteLLM EC2 의 보안 그룹, `9090/tcp` ← LiteLLM EC2 의 보안 그룹 (MinIO, 미디어 업로드용), `22/tcp` ← 관리자 IP |
| 열지 않을 포트 | `3031` (AI Gateway, 평문 HTTP). Docker 가 게시한 포트는 `ufw` 같은 호스트 방화벽으로 막히지 않으므로 **보안 그룹에서 차단**합니다 |

UI 는 인터넷에 열지 않고 SSH 터널로 접속합니다. (6단계)

### 2. Docker 설치 (Amazon Linux 2023) ###

```
sudo dnf install -y docker git
sudo systemctl enable --now docker
sudo usermod -aG docker ec2-user
newgrp docker

# docker compose 플러그인 (AL2023 기본 저장소에 없을 수 있어 수동 설치)
sudo mkdir -p /usr/local/lib/docker/cli-plugins
sudo curl -SL https://github.com/docker/compose/releases/latest/download/docker-compose-linux-$(uname -m) \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
sudo chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
docker compose version
```

### 3. Langfuse 내려받기 및 시크릿 변경 ###

```
git clone https://github.com/langfuse/langfuse.git
cd langfuse
grep -n "CHANGEME" docker-compose.yml
```

`# CHANGEME` 로 표시된 값을 모두 바꿉니다. 공식 문서 기준 대상은 다음과 같습니다.

| 변수 | 비고 |
| :--- | :--- |
| `POSTGRES_PASSWORD`, `DATABASE_URL` | `DATABASE_URL` 안의 비밀번호도 같은 값으로 |
| `SALT`, `ENCRYPTION_KEY`, `NEXTAUTH_SECRET` | `ENCRYPTION_KEY` 는 `openssl rand -hex 32` (64자리 hex) |
| `CLICKHOUSE_PASSWORD`, `REDIS_AUTH` | |
| `MINIO_ROOT_PASSWORD` | |
| `LANGFUSE_S3_EVENT_UPLOAD_SECRET_ACCESS_KEY`, `LANGFUSE_S3_MEDIA_UPLOAD_SECRET_ACCESS_KEY`, `LANGFUSE_S3_BATCH_EXPORT_SECRET_ACCESS_KEY` | **세 값 모두 `MINIO_ROOT_PASSWORD` 와 같아야 함** |

```
# 값 생성 예
openssl rand -hex 32     # ENCRYPTION_KEY
openssl rand -base64 32  # 그 외 비밀번호/시크릿
```

추가로 다음 값을 설정합니다.

* `NEXTAUTH_URL=http://localhost:3000` — 브라우저로 접속하는 주소입니다. 이 문서는 SSH 터널(`localhost:3000`)로 접속하므로 localhost 를 씁니다. 사설 IP 로 직접 접속한다면 `http://<사설IP>:3000` 으로 바꿉니다.
* `LANGFUSE_S3_MEDIA_UPLOAD_ENDPOINT` — LiteLLM(미디어 업로드)과 브라우저가 접근하는 MinIO 주소입니다. 이미지 등 미디어를 기록하지 않으면 기본값으로 두어도 됩니다.

> [!NOTE]
> 공식 문서에 시크릿을 무작위로 생성해 주는 스크립트가 안내되어 있으므로 [Docker Compose 문서](https://langfuse.com/self-hosting/deployment/docker-compose)를 함께 확인합니다. `.env` 를 쓸 경우 `=` 양옆에 공백을 넣지 않습니다.

### 4. 로그 로테이션 설정 ###

기본 json-file 로그 드라이버는 디스크를 가득 채울 수 있으므로 로테이션을 설정합니다. (공식 문서 권고)

```
sudo tee /etc/docker/daemon.json <<'EOF'
{ "log-driver": "json-file", "log-opts": { "max-size": "50m", "max-file": "3" } }
EOF
sudo systemctl restart docker
```

### 5. 기동 및 상태 확인 ###

```
docker compose up -d
docker compose ps

# 보통 2~3분 후 정상 응답
curl -sf http://localhost:3000/api/public/health && echo OK
```

### 6. UI 접속 및 API 키 발급 ###

로컬 PC 에서 SSH 터널을 엽니다.

```
ssh -N -L 3000:localhost:3000 ec2-user@<Langfuse EC2 퍼블릭 IP 또는 Bastion 경유>
```

1. 브라우저에서 `http://localhost:3000` 접속 → **Sign up** 으로 첫 사용자 생성 (기본 로그인 계정은 없음)
2. Organization, Project 생성
3. Project **Settings → API Keys** 에서 키 생성 → `Public Key (pk-lf-...)`, `Secret Key (sk-lf-...)` 복사

### 7. LiteLLM 설정 ###

LiteLLM EC2 에서 `~/litellm/.env` 에 추가합니다.

```
cat >> ~/litellm/.env <<'EOF'
LANGFUSE_PUBLIC_KEY=pk-lf-xxxx
LANGFUSE_SECRET_KEY=sk-lf-xxxx
LANGFUSE_HOST=http://<Langfuse EC2 사설 IP>:3000
LITELLM_OTEL_V2=true
LITELLM_OTEL_LANGFUSE_SPAN_SCOPE=llm_only
OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT=span_only
EOF
chmod 600 ~/litellm/.env
```

| 변수 | 의미 |
| :--- | :--- |
| `LANGFUSE_HOST` | 셀프 호스팅 주소. LiteLLM 이 뒤에 `/api/public/otel` 을 붙여 전송 |
| `LITELLM_OTEL_V2=true` | OTel v2 활성화 스위치 (기본 off) |
| `LITELLM_OTEL_LANGFUSE_SPAN_SCOPE=llm_only` | 모델 호출 span 만 전송. 기본값 `full` 은 수집량이 크게 늘 수 있어 문서가 `llm_only` 권장 |
| `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT=span_only` | 프롬프트·응답 내용 기록. **빼면 Langfuse 에 입력/출력이 빈 값으로 보임** (내용을 남기면 안 되는 환경이면 생략) |

`~/litellm/config.yaml` 의 `litellm_settings.callbacks` 에 `langfuse_otel` 을 추가합니다. 이미 다른 콜백이 있으면 **목록에 함께** 넣습니다.

```yaml
litellm_settings:
  callbacks: ["websearch_interception", "langfuse_otel"]   # 웹 검색 연동을 쓰지 않으면 ["langfuse_otel"]
```

> [!IMPORTANT]
> `--env-file` 은 컨테이너를 **생성할 때만** 읽힙니다. `.env` 를 바꿨다면 `docker restart` 로는 반영되지 않으므로 컨테이너를 다시 만듭니다.

```
sudo docker rm -f litellm-proxy
sudo docker run -d \
  --name litellm-proxy \
  --restart always \
  -p 127.0.0.1:4000:4000 \
  -v ~/litellm/config.yaml:/app/config.yaml \
  --env-file ~/litellm/.env \
  ghcr.io/berriai/litellm:<버전 태그> \
  --config /app/config.yaml --port 4000

sudo docker logs --tail 50 litellm-proxy
```

LiteLLM EC2 에서 Langfuse 로 연결되는지 먼저 확인합니다.

```
curl -sf http://<Langfuse EC2 사설 IP>:3000/api/public/health && echo OK
```

### 8. 동작 확인 ###

```
source ~/litellm/.env
curl -s http://127.0.0.1:4000/v1/chat/completions \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" -H "Content-Type: application/json" \
  -d '{"model":"<config.yaml 의 model_name>","messages":[{"role":"user","content":"hello"}],
       "metadata":{"trace_name":"langfuse-test","session_id":"test-session-1","tags":["smoke-test"]}}'
```

Langfuse UI 의 **Tracing** 에서 `langfuse-test` 트레이스와 토큰·비용이 보이면 성공입니다. 이후 로컬 PC 에서 Claude Code 를 사용하면 호출이 같은 프로젝트에 쌓입니다.

* 가상 키·팀 정보(`user_api_key_*`, `team_id`, `team_alias`)는 인증된 키에서 자동으로 붙습니다. 요청 `metadata` 로 호출자가 바꿀 수 없으므로 **사용자·팀별 사용량 집계**에 그대로 쓸 수 있습니다.
* 키 정보를 남기지 않으려면 `litellm_settings` 에 `redact_user_api_key_info: true` 를 설정합니다.

### 문제 해결 ###

| 증상 | 확인할 것 |
| :--- | :--- |
| 트레이스가 전혀 안 보임 | `LITELLM_OTEL_V2=true` 누락, 컨테이너 재생성 안 함(`docker restart` 만 함), 보안 그룹 `3000` 미허용, `LANGFUSE_HOST` 오타 |
| LiteLLM 로그에 404 | Langfuse 서버가 v2 이거나 3.63.0 미만. OTel 엔드포인트(`/api/public/otel/v1/traces`)가 없음 → Langfuse 업그레이드 |
| 트레이스는 있는데 입력/출력이 비어 있음 | `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT=span_only` 누락 |
| 413 응답 | Langfuse 앞에 둔 리버스 프록시의 요청 크기 제한. LiteLLM 이 배치를 나눠 재시도하지만 제한을 늘리는 것이 좋음 |
| 디스크 부족 | 4단계 로그 로테이션, ClickHouse·MinIO 데이터 볼륨 크기 확인 |

### 운영 메모 ###

| 항목 | 내용 |
| :--- | :--- |
| 업그레이드 | `docker compose down` 후 `docker compose up -d --pull always`. **Langfuse 서버를 먼저 올리고 LiteLLM 을 올립니다** (LiteLLM 문서 권고) |
| 버전 | Langfuse 서버 3.63.0 이상 필요. LiteLLM 은 보안 권고 반영 버전(v1.108.35(LTS), v1.112.9, v1.113.7, v1.114.1 이상 패치 버전 또는 v1.115.x) 사용 |
| 백업 | Postgres·ClickHouse·MinIO 볼륨을 직접 백업 (EBS 스냅샷 등) |
| 비용 | 사용하지 않을 때는 Langfuse EC2 를 중지 |
| 개인정보 | 프롬프트·응답이 그대로 저장되므로 보존 기간과 접근 권한을 정합니다. 내용을 남기면 안 되면 `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT` 를 설정하지 않습니다 |

### 참고 ###

* [Langfuse - Docker Compose 배포](https://langfuse.com/self-hosting/deployment/docker-compose)
* [LiteLLM - Langfuse 연동](https://docs.litellm.ai/docs/observability/langfuse_integration)
* [LiteLLM - OpenTelemetry v2 (`langfuse_otel`)](https://docs.litellm.ai/docs/observability/opentelemetry_v2)
* [LiteLLM - Proxy Logging](https://docs.litellm.ai/docs/proxy/logging)
