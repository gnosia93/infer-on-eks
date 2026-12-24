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

#### 3. 파라미터 스토어 저장
```
GENERATED_KEY="sk-$(openssl rand -hex 24)"
echo "생성된 키: $GENERATED_KEY"

aws ssm put-parameter \
  --name "/litellm/master_key" \
  --value "$GENERATED_KEY" \
  --type "SecureString" \
  --overwrite

unset GENERATED_KEY
```
• 사전 조건: EC2 인스턴스에 연결된 IAM 역할(Role)에 ssm:PutParameter 및 ssm:GetParameter 권한이 있어야 합니다. (리전 지정이 필요하면 --region ap-northeast-2 옵션을 추가하세요.)


#### 3. 컨테이너 실행 (--restart always 적용)
```
sudo docker run -d \
  --name litellm-proxy \
  --restart always \
  -p 127.0.0.1:4000:4000 \
  -v ~/litellm/config.yaml:/app/config.yaml \
  -e LITELLM_MASTER_KEY="$(aws ssm get-parameter --name '/litellm/master_key' --with-decryption --query 'Parameter.Value' --output text)" \
  ghcr.io/berriai/litellm:main-latest \
  --config /app/config.yaml --port 4000
```
