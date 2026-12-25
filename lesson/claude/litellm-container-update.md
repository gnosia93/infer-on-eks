## LiteLLM 컨테이너 자동 업데이트 (매일 1회) ##

매일 정해진 시간에 새 이미지를 받아 보고, 바뀌었을 때만 컨테이너를 교체합니다. 새 버전이 기동에 실패하면 이전 컨테이너로 자동 복구합니다.
Amazon Linux 2023 에는 cron 이 기본 설치되어 있지 않아 systemd timer 를 사용합니다.

> [!WARNING]
> `main-latest` 는 개발 브랜치 빌드라 자동 교체 시 검증되지 않은 버전이 올라올 수 있습니다. 자동 업데이트에는 `main-stable` 을 사용합니다.

#### 1. 업데이트 스크립트

```
sudo tee /usr/local/bin/litellm-update.sh > /dev/null <<'EOF'
#!/bin/bash
set -euo pipefail

IMAGE="ghcr.io/berriai/litellm:main-stable"
NAME="litellm-proxy"
DIR="/home/ec2-user/litellm"

run_container() {
  docker run -d \
    --name "$NAME" \
    --restart always \
    -p 127.0.0.1:4000:4000 \
    -v "$DIR/config.yaml:/app/config.yaml:ro" \
    --env-file "$DIR/.env" \
    "$IMAGE" \
    --config /app/config.yaml --port 4000 > /dev/null
}

healthy() {
  for _ in $(seq 1 30); do
    curl -sf http://127.0.0.1:4000/health/liveliness > /dev/null && return 0
    sleep 2
  done
  return 1
}

docker pull -q "$IMAGE" > /dev/null
NEW_ID=$(docker image inspect -f '{{.Id}}' "$IMAGE")
CUR_ID=$(docker inspect -f '{{.Image}}' "$NAME" 2>/dev/null || echo none)

if [ "$NEW_ID" = "$CUR_ID" ]; then
  echo "최신 버전 사용 중. 변경 없음."
  exit 0
fi

echo "새 이미지 발견. 교체 시작."
docker rm -f "${NAME}-old" > /dev/null 2>&1 || true
if [ "$CUR_ID" != "none" ]; then
  docker stop "$NAME" > /dev/null
  docker rename "$NAME" "${NAME}-old"
fi

if run_container && healthy; then
  echo "교체 완료."
  docker rm "${NAME}-old" > /dev/null 2>&1 || true
  docker image prune -f > /dev/null
else
  echo "새 버전 기동 실패. 이전 버전으로 복구." >&2
  docker logs --tail 50 "$NAME" >&2 || true
  docker rm -f "$NAME" > /dev/null 2>&1 || true
  if [ "$CUR_ID" != "none" ]; then
    docker rename "${NAME}-old" "$NAME"
    docker start "$NAME" > /dev/null
  fi
  exit 1
fi
EOF
sudo chmod 700 /usr/local/bin/litellm-update.sh
```

> 스크립트는 root 로 실행되므로 `~` 대신 `/home/ec2-user/litellm` 절대 경로를 사용합니다.
> 폴더 단위 마운트(`-v ~/litellm:/app/litellm:ro`)를 쓰는 경우 `-v` 와 `--config` 경로를 맞춰 수정합니다.

#### 2. systemd service / timer

```
sudo tee /etc/systemd/system/litellm-update.service > /dev/null <<'EOF'
[Unit]
Description=Update LiteLLM container
After=docker.service network-online.target
Requires=docker.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/litellm-update.sh
EOF

sudo tee /etc/systemd/system/litellm-update.timer > /dev/null <<'EOF'
[Unit]
Description=Daily LiteLLM update

[Timer]
OnCalendar=*-*-* 04:00:00 Asia/Seoul
RandomizedDelaySec=10m
Persistent=true

[Install]
WantedBy=timers.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now litellm-update.timer
```

| 설정 | 의미 |
| :--- | :--- |
| `OnCalendar=*-*-* 04:00:00 Asia/Seoul` | 매일 새벽 4시(한국 시간) 실행 |
| `RandomizedDelaySec=10m` | 실행 시각을 최대 10분 무작위로 늦춤 |
| `Persistent=true` | 예정 시각에 인스턴스가 꺼져 있었으면 다음 부팅 시 바로 실행 |

#### 3. 확인

```
sudo systemctl start litellm-update.service      # 지금 한 번 실행
sudo journalctl -u litellm-update.service -n 30  # 실행 결과 로그
systemctl list-timers litellm-update.timer       # 다음 실행 예정 시각
```

처음 실행하면 기존 `main-latest` 컨테이너가 `main-stable` 컨테이너로 교체됩니다. 이후에는 이미지가 바뀐 날에만 교체합니다.

#### 주의 사항

* 교체하는 동안 10 ~ 60초 정도 LiteLLM 이 응답하지 않습니다.
* 자동 업데이트를 끄려면 `sudo systemctl disable --now litellm-update.timer`
* 안정성을 더 원하면 특정 버전 태그로 고정하고, 릴리스 노트를 확인한 뒤 직접 올립니다.
