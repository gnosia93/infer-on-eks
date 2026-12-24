## EC2 에 LiteLLM 설치하기 ##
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
GENERATED_KEY="sk-$(openssl rand -hex 24)"
echo "생성된 키: $GENERATED_KEY"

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
# master_key: os.environ/LITELLM_MASTER_KEY
  master_key: sk-1234567890         # 외부 호출 시 사용할 인증 키 (원하는 값으로 변경)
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
  --env-file ~/litellm/.env \
  -v ~/litellm/config.yaml:/app/config.yaml \
  -e LITELLM_MASTER_KEY="$(aws ssm get-parameter --name '/litellm/master_key' --with-decryption --query 'Parameter.Value' --output text)" \
  ghcr.io/berriai/litellm:main-latest \
  --config /app/config.yaml --port 4000
```
