#### 1. 도커 설치
```
sudo apt-get update
sudo apt-get install -y docker.io

sudo systemctl enable docker
sudo systemctl start docker

sudo usermod -aG docker $USER
```

#### 2. LiteLLM 설정 파일 생성
```
mkdir -p ~/litellm
cd ~/litellm
vi config.yaml
```
```
model_list:
  - model_name: opus-5-5
    litellm_params:
      model: bedrock/us.anthropic.claude-opus-5-5
      aws_region_name: us-east-1
general_settings:
  master_key: os.environ/LITELLM_MASTER_KEY
```

#### 3. 컨테이너 실행 (--restart always 적용)
```
sudo docker run -d \
  --name litellm-proxy \
  --restart always \
  -p 127.0.0.1:4000:4000 \
  -v ~/litellm/config.yaml:/app/config.yaml \
  ghcr.io/berriai/litellm:main-latest \
  --config /app/config.yaml --port 4000
```
