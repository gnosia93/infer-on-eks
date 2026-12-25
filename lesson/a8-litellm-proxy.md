# 🚀 AWS EKS 기반 LiteLLM Proxy & Bedrock 연동 가이드

---

## 1. 🗺️ 시스템 아키텍처

![](https://github.com/gnosia93/infer-on-eks/blob/main/images/eks-litellm-bedrock.jpg)

### 🔄 트래픽 흐름 요약
1. **요청 진입 (Downstream ➔ ALB):** 집 PC에서 OpenAI API 표준 규격(`Authorization: Bearer <MASTER_KEY>`)으로 요청을 전송합니다.
2. **방화벽 & 인증 검증 (ALB ➔ LiteLLM Pod):** ALB 보안 그룹에서 허용된 `/32` IP인지 검증한 뒤, 무상태(Stateless) 구조의 LiteLLM 파드들로 트래픽을 분산합니다. (`master_key` 불일치 시 `401 Unauthorized` 차단)
3. **모델 추론 호출 (LiteLLM Pod ➔ Upstream):** 파드에 연결된 IAM Role(IRSA) 권한을 이용해 AWS Bedrock(`Claude Opus 5.5`)을 호출하고 응답을 반환합니다.

---

## 2. 📌 핵심 설계 요약

| 구분 | 구성 요소 | 역할 및 핵심 설계 포인트 |
| :--- | :--- | :--- |
| **다운스트림** | 집 PC / AI 도구 | 표준 OpenAI SDK 규격(`base_url`, `api_key`)을 그대로 사용하여 호출 |
| **방화벽 제어** | Gateway API (ALB) | `0.0.0.0/0` 개방 금지. `LoadBalancerConfiguration`의 `sourceRanges`에 허용 IP만 **`/32` 화이트리스트**로 등록 (사내 보안 스캐너 대응) |
| **인증 & 바인딩** | Secret + ConfigMap | `Secret` ➔ `envFrom`(OS 환경변수) ➔ `ConfigMap`의 `os.environ/`으로 치환되는 **2단계 보안 주입** |
| **확장성** | Deployment (`replicas: 2`) | 매 요청마다 전체 프롬프트를 전송하는 **무상태(Stateless)** 구조로 DB/Redis 없이 수평 확장 가능 |
| **업스트림** | AWS Bedrock | `ServiceAccount(IRSA)`를 통해 파드에 AWS Key 하드코딩 없이 `Claude Opus 5.5` 안전 호출 |

> 💡 **보안 운영 팁:** 정식 운영 및 사내 보안 감사 대비 시에는 Gateway 리스너에 AWS ACM 인증서를 연결해 **HTTPS(`443`)** 통신을 적용하고, 불필요한 웹 UI(`/ui`, `/docs`) 접근을 차단하는 것을 권장합니다.

---

## 3. 📦 EKS 통합 배포 스펙 (`litellm-opus-5-5.yaml`)

아래 전체 매니페스트를 저장한 뒤 `kubectl apply -f litellm-opus-5-5.yaml` 명령어로 한 번에 배포할 수 있습니다.

```yaml
# 1. 인증 키 저장 (Secret)
apiVersion: v1
kind: Secret
metadata:
  name: litellm-secret
type: Opaque
stringData:
  LITELLM_MASTER_KEY: "<MASTER_KEY>" # 외부 호출 시 사용할 Master Key. sk-로 시작 (예: sk-$(openssl rand -hex 24))
---
# 2. 모델 라우팅 설정 (ConfigMap)
apiVersion: v1
kind: ConfigMap
metadata:
  name: litellm-config
data:
  config.yaml: |
    model_list:
      - model_name: claude-opus-5-5
        litellm_params:
          model: bedrock/global.anthropic.claude-opus-5-5
          aws_region_name: us-east-1
      - model_name: claude-sonnet-5-5
        litellm_params:
          model: bedrock/global.anthropic.claude-sonnet-5-5
          aws_region_name: us-east-1    
    general_settings:
      master_key: os.environ/LITELLM_MASTER_KEY
---
# 3. Bedrock 호출 권한 연결 (IRSA)
apiVersion: v1
kind: ServiceAccount
metadata:
  name: litellm-sa
  annotations:
    eks.amazonaws.com/role-arn: arn:aws:iam::<AWS-계정-ID>:role/<Bedrock-호출-IAM-Role>
---
# 4. LiteLLM 프록시 파드 배포 (Deployment)
apiVersion: apps/v1
kind: Deployment
metadata:
  name: litellm-deployment
spec:
  replicas: 2 # 무상태 구조이므로 다중 파드 확장 가능
  selector:
    matchLabels:
      app: litellm
  template:
    metadata:
      labels:
        app: litellm
    spec:
      serviceAccountName: litellm-sa
      containers:
        - name: litellm
          image: ghcr.io/berriai/litellm:v1.108.35   # 고정 버전 (main-latest 같은 이동 태그는 운영에 쓰지 않음)
          args: ["--config", "/app/config/config.yaml", "--port", "4000"]
          ports:
            - containerPort: 4000
          envFrom:
            - secretRef:
                name: litellm-secret
          volumeMounts:
            - name: config-volume
              mountPath: /app/config
          resources:
            requests:
              cpu: "250m"
              memory: "512Mi"
            limits:
              cpu: "1000m"
              memory: "1Gi"
      volumes:
        - name: config-volume
          configMap:
            name: litellm-config
---
# 5. 클러스터 내부 서비스 (ClusterIP)
apiVersion: v1
kind: Service
metadata:
  name: litellm-service
spec:
  type: ClusterIP
  selector:
    app: litellm
  ports:
    - name: http
      protocol: TCP
      port: 4000
      targetPort: 4000
---
# 6. 외부 노출 및 /32 IP 방화벽 제어 (Gateway API)
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: alb
spec:
  controllerName: gateway.k8s.aws/alb
---
# ALB 전용 설정 분리 (AWS Load Balancer Controller 표준)
apiVersion: gateway.k8s.aws/v1
kind: LoadBalancerConfiguration
metadata:
  name: litellm-lb-config
spec:
  scheme: internet-facing
  sourceRanges:                 # ALB 접근을 허용할 IP (/32). 지정하지 않으면 0.0.0.0/0이 허용됨
    - <허용할 IP>/32
---
# 타깃 그룹을 파드 IP로 등록 (기본값 instance는 nodePort를 타깃으로 쓰므로 ClusterIP Service에서는 ip로 지정)
apiVersion: gateway.k8s.aws/v1
kind: TargetGroupConfiguration
metadata:
  name: litellm-tg-config
spec:
  targetReference:
    name: litellm-service
  defaultConfiguration:
    targetType: ip
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: litellm-gateway
spec:
  gatewayClassName: alb
  infrastructure:
    parametersRef:
      group: gateway.k8s.aws
      kind: LoadBalancerConfiguration
      name: litellm-lb-config
  listeners:
    - name: http
      protocol: HTTP
      port: 80
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: litellm-route
spec:
  parentRefs:
    - name: litellm-gateway
  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /
      backendRefs:
        - name: litellm-service
          port: 4000
```

> [!TIP]
> 이미 만들어 둔 보안 그룹을 쓰는 경우 (sourceRanges 대신)
> ```
> apiVersion: gateway.k8s.aws/v1
> kind: LoadBalancerConfiguration
> metadata:
>   name: litellm-lb-config
> spec:
>   scheme: internet-facing
>   securityGroups:
>     - sg-0123456789abcdef0
>   manageBackendSecurityGroupRules: true
> ```
---

> [!TIP]
> Gateway API
> 
> 외부 트래픽의 안전한 수용과 유연한 라우팅을 위해 Kubernetes 표준 Gateway API 아키텍처를 적용했습니다. 인프라 영역에서는 컨트롤러 템플릿인 GatewayClass를 기반으로 Gateway 리소스가 실제 클라우드 로드밸런서(ALB)를 생성하고 허용된 IP 대역의 트래픽만 필터링하며, 애플리케이션 영역에서는 HTTPRoute와 GRPCRoute가 요청 경로와 프로토콜에 맞춰 백엔드 서비스로 트래픽을 전달합니다. 또한 필요에 따라 ReferenceGrant나 BackendTLSPolicy 같은 확장 CRD를 활용해 네임스페이스 간 안전한 리소스 참조와 구간 암호화까지 선언적으로 제어할 수 있습니다.

---
## 4. ⚡ 운영 및 호출 치트시트 (Cheat Sheet)

### 🔄 허용 IP(sourceRanges) 변경
```bash
kubectl patch loadbalancerconfiguration litellm-lb-config --type merge \
  -p "{\"spec\":{\"sourceRanges\":[\"$(curl -s ifconfig.me)/32\"]}}"
```

### 🐍 Python 클라이언트 호출 테스트
```python
from openai import OpenAI

client = OpenAI(
    api_key="<MASTER_KEY>",
    base_url="http://<ALB-도메인-주소>/v1"
)

response = client.chat.completions.create(
    model="claude-opus-5-5",
    messages=[{"role": "user", "content": "안녕? 연결 테스트야."}]
)
print(response.choices[0].message.content)
```

### 🧪 터미널 `curl` 빠른 상태 확인
```bash
curl -X POST "http://<ALB-도메인-주소>/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <MASTER_KEY>" \
  -d '{"model": "claude-opus-5-5", "messages": [{"role": "user", "content": "Ping"}]}'
```

## 레퍼런스 ##

* https://kubernetes.io/ko/docs/concepts/services-networking/gateway/
