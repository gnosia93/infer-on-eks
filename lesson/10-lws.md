LeaderWorkerSet(LWS)은 파드 여러 개를 하나의 그룹(리더 1 + 워커 N)으로 묶어 배포하는 쿠버네티스 API다. 모델 하나를 여러 노드에 나눠 올리는 멀티노드 추론에 쓴다. 이 장에서는 먼저 Graviton CPU 노드에서 LWS로 작은 모델을 띄우고, GPU 노드에서 Ray로 파이프라인 병렬(PP=2)을 구성한다.

아래 절차는 2026-12에 LWS v1.1.0, vLLM v0.36.0(CPU), v0.33.0(GPU)으로 테스트했다.

> [!IMPORTANT]
> vLLM CPU 백엔드는 Ray 분산 실행기를 지원하지 않는다(`ValueError: current platform cpu does not support ray`). 그래서 CPU에서는 파드 여러 개에 모델을 나눠 올릴 수 없고, 그룹당 파드 1개로 독립 서빙만 할 수 있다. 멀티노드 구조(리더 + 워커 + Ray)는 GPU에서만 동작한다.

### LWS 설치 ###
```
# 최신 릴리스 버전 확인 후 사용 (예: v1.1.0, 2026-12 기준 최신)
VERSION=v1.1.0
kubectl apply --server-side -f \
  https://github.com/kubernetes-sigs/lws/releases/download/${VERSION}/manifests.yaml

kubectl -n lws-system rollout status deploy/lws-controller-manager
```

### 1. Graviton CPU NodePool ###
C2에서 만든 Karpenter에는 GPU NodePool만 있다. arm64 노드를 띄울 EC2NodeClass와 NodePool을 만든다. 매니페스트의 `workload: llm-inference` 레이블로 이 풀을 고른다.
```
kubectl apply -f - <<'EOF'
apiVersion: karpenter.k8s.aws/v1
kind: EC2NodeClass
metadata:
  name: cpu
spec:
  amiSelectorTerms:
    - alias: al2023@latest
  role: eksctl-KarpenterNodeRole-infer-on-eks
  subnetSelectorTerms:
    - tags: {karpenter.sh/discovery: infer-on-eks}
  securityGroupSelectorTerms:
    - tags: {karpenter.sh/discovery: infer-on-eks}
  blockDeviceMappings:
    - deviceName: /dev/xvda
      ebs: {volumeSize: 100Gi, volumeType: gp3}
---
apiVersion: karpenter.sh/v1
kind: NodePool
metadata:
  name: cpu-arm64
spec:
  template:
    metadata:
      labels:
        workload: llm-inference
    spec:
      nodeClassRef: {group: karpenter.k8s.aws, kind: EC2NodeClass, name: cpu}
      requirements:
        - {key: kubernetes.io/arch, operator: In, values: [arm64]}
        - {key: karpenter.k8s.aws/instance-family, operator: In, values: [m7g, m8g, c7g, c8g]}
        - {key: karpenter.k8s.aws/instance-size, operator: In, values: [2xlarge, 4xlarge]}
        - {key: karpenter.sh/capacity-type, operator: In, values: [on-demand]}
  limits:
    cpu: 32
  disruption:
    consolidationPolicy: WhenEmptyOrUnderutilized
    consolidateAfter: 5m
EOF
```

### 2. 네임스페이스와 시크릿 ###
```
kubectl create namespace llm

# 게이트 모델(예: meta-llama/Llama-3.2-1B-Instruct)을 쓸 때만 만든다. 공개 모델이면 건너뛴다.
kubectl -n llm create secret generic hf-token \
  --from-literal=token="<YOUR_HF_TOKEN>"
```
* 매니페스트는 `hf-token`을 `optional: true`로 참조하므로 시크릿이 없어도 파드가 뜬다. 잘못된 토큰을 넣으면 공개 모델도 401로 받지 못하므로, 공개 모델을 쓸 때는 시크릿을 만들지 않는다.
* 아래 예시는 토큰이 필요 없는 `Qwen/Qwen2.5-0.5B-Instruct`를 쓴다. Llama 3.2를 쓰려면 Meta 라이선스에 동의하고 HF에서 접근 승인을 받은 뒤 `MODEL_ID`만 바꾼다.

### 3. CPU LeaderWorkerSet (그룹당 파드 1개) ###
매니페스트 안의 `${MODEL_ID}` 같은 변수는 컨테이너 안에서 풀려야 하므로, heredoc을 `'EOF'`처럼 따옴표로 감싼다. 따옴표가 없으면 파일을 만드는 순간 셸이 빈 값으로 바꿔 버린다.
```
cat <<'EOF' > lws-vllm-cpu.yaml
apiVersion: leaderworkerset.x-k8s.io/v1
kind: LeaderWorkerSet
metadata:
  name: vllm-1b
  namespace: llm
spec:
  replicas: 2                          # 독립 서빙 그룹 2개
  leaderWorkerTemplate:
    size: 1                            # 그룹당 파드 1개 (CPU는 멀티노드 분산 불가)
    workerTemplate:                    # size: 1이면 workerTemplate만 쓴다 (필수 필드)
      metadata:
        labels:
          role: leader
      spec:
        nodeSelector:
          kubernetes.io/arch: arm64    # Graviton 노드
          workload: llm-inference
        containers:
          - name: vllm
            image: vllm/vllm-openai-cpu:v0.36.0-arm64
            env:
              - name: HUGGING_FACE_HUB_TOKEN
                valueFrom:
                  secretKeyRef: { name: hf-token, key: token, optional: true }
              - name: MODEL_ID
                value: "Qwen/Qwen2.5-0.5B-Instruct"
              - name: VLLM_CPU_KVCACHE_SPACE   # KV 캐시 크기(GiB). 기본값은 메모리 limit을 넘어 기동에 실패한다
                value: "4"
            command: ["/bin/bash", "-c"]
            args:
              - |
                vllm serve "${MODEL_ID}" \
                  --host 0.0.0.0 --port 8080 \
                  --dtype bfloat16 \
                  --max-model-len 4096
            ports:
              - containerPort: 8080
            resources:
              requests: { cpu: "6", memory: "12Gi" }
              limits:   { cpu: "7", memory: "16Gi" }
            readinessProbe:
              httpGet: { path: /health, port: 8080 }
              initialDelaySeconds: 60
              periodSeconds: 10
            volumeMounts:
              - { name: dshm, mountPath: /dev/shm }
        volumes:
          - name: dshm
            emptyDir: { medium: Memory, sizeLimit: 4Gi }
---
apiVersion: v1
kind: Service
metadata:
  name: vllm-1b-svc
  namespace: llm
spec:
  type: ClusterIP                      # 내부 전용 (보안 기본값)
  selector:
    leaderworkerset.sigs.k8s.io/name: vllm-1b
    role: leader
  ports:
    - port: 80
      targetPort: 8080
EOF
```
* 이미지: Arm용 공식 CPU 이미지 `vllm/vllm-openai-cpu:<버전>-arm64`(Docker Hub)를 버전을 고정해서 쓴다. `latest-arm64`는 매일 바뀐다.
* KV 캐시: `VLLM_CPU_KVCACHE_SPACE`를 지정하지 않으면 vLLM이 KV 캐시로 12.5GiB를 잡으려다 메모리 limit(16Gi) 안에서 공간이 부족해 기동에 실패하고, 파드가 계속 다시 만들어진다.

### 4. 배포와 테스트 ###
```
kubectl apply -f lws-vllm-cpu.yaml
kubectl -n llm get pods -o wide          # vllm-1b-0, vllm-1b-1
kubectl -n llm wait --for=condition=Ready pod -l leaderworkerset.sigs.k8s.io/name=vllm-1b --timeout=15m

kubectl -n llm port-forward svc/vllm-1b-svc 8080:80 >/dev/null 2>&1 &
PF_PID=$!; sleep 3

curl -s http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"Qwen/Qwen2.5-0.5B-Instruct",
       "messages":[{"role":"user","content":"안녕"}],"max_tokens":128}' | jq -r '.choices[0].message.content'

kill $PF_PID
```
* 노드: Karpenter가 c7g.4xlarge 1대를 띄우고 두 파드를 같은 노드에 올렸다. 노드가 뜨는 데 약 1분, vLLM이 Ready가 되는 데 2~5분이 걸렸다(CPU에서 모델을 컴파일하는 시간 포함).

### 5. GPU 멀티노드 (Ray + 파이프라인 병렬) ###
GPU에서는 리더 1 + 워커 1을 한 그룹으로 묶고, 리더가 Ray 헤드, 워커가 Ray 워커가 되어 모델을 파이프라인 단계 2개로 나눠 올린다. 아래는 GPU 1장짜리 파드 2개로 구성을 확인하는 예시다.

```
# Ray는 토큰 인증이 기본으로 켜져 있다. 리더와 워커가 같은 토큰을 쓰도록 시크릿을 만든다.
kubectl -n llm create secret generic ray-auth --from-literal=token="$(openssl rand -hex 32)"

cat <<'EOF' > lws-vllm-gpu.yaml
apiVersion: leaderworkerset.x-k8s.io/v1
kind: LeaderWorkerSet
metadata:
  name: vllm-gpu
  namespace: llm
spec:
  replicas: 1                          # 모델 서버 그룹 수
  leaderWorkerTemplate:
    size: 2                            # 그룹당 파드 수 = 리더 1 + 워커 1 = 파이프라인 단계 수
    restartPolicy: RecreateGroupOnPodRestart
    leaderTemplate:
      metadata:
        labels:
          role: leader
      spec:
        nodeSelector:
          karpenter.sh/nodepool: gpu
        tolerations:
          - {key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}
        containers:
          - name: vllm-leader
            image: vllm/vllm-openai:v0.33.0
            env:
              - name: HUGGING_FACE_HUB_TOKEN
                valueFrom:
                  secretKeyRef: { name: hf-token, key: token, optional: true }
              - name: MODEL_ID
                value: "Qwen/Qwen2.5-0.5B-Instruct"
              - name: RAY_PORT
                value: "6379"
              - name: RAY_AUTH_TOKEN
                valueFrom:
                  secretKeyRef: { name: ray-auth, key: token }
            command: ["/bin/bash", "-c"]
            args:
              - |
                set -e
                pip install -q "ray[default]"      # vLLM 공식 이미지에는 Ray가 없다
                # 1) Ray 헤드 기동
                ray start --head --port=${RAY_PORT} --disable-usage-stats
                # 2) 그룹 내 전체 파드(=size)가 Ray에 붙을 때까지 대기
                until [ "$(ray status 2>/dev/null | grep -c node_)" -ge "${LWS_GROUP_SIZE}" ]; do
                  echo "waiting for ray workers..."; sleep 5
                done
                # 3) vLLM 서빙 (2파드에 파이프라인 분할)
                vllm serve "${MODEL_ID}" \
                  --host 0.0.0.0 --port 8080 \
                  --pipeline-parallel-size 2 \
                  --tensor-parallel-size 1 \
                  --distributed-executor-backend ray \
                  --max-model-len 4096
            ports:
              - containerPort: 8080
            resources:
              requests: { cpu: "6", memory: "24Gi" }
              limits:   { memory: "48Gi", nvidia.com/gpu: "1" }
            readinessProbe:
              httpGet: { path: /health, port: 8080 }
              initialDelaySeconds: 60
              periodSeconds: 10
            volumeMounts:
              - { name: dshm, mountPath: /dev/shm }
        volumes:
          - name: dshm
            emptyDir: { medium: Memory, sizeLimit: 4Gi }
    workerTemplate:
      spec:
        nodeSelector:
          karpenter.sh/nodepool: gpu
        tolerations:
          - {key: nvidia.com/gpu, operator: Exists, effect: NoSchedule}
        containers:
          - name: vllm-worker
            image: vllm/vllm-openai:v0.33.0
            env:
              - name: HUGGING_FACE_HUB_TOKEN
                valueFrom:
                  secretKeyRef: { name: hf-token, key: token, optional: true }
              - name: RAY_PORT
                value: "6379"
              - name: RAY_AUTH_TOKEN
                valueFrom:
                  secretKeyRef: { name: ray-auth, key: token }
            command: ["/bin/bash", "-c"]
            args:
              - |
                set -e
                pip install -q "ray[default]"
                # 리더 주소는 LWS가 주입 (LWS_LEADER_ADDRESS)
                ray start --address="${LWS_LEADER_ADDRESS}:${RAY_PORT}" --block
            resources:
              requests: { cpu: "6", memory: "24Gi" }
              limits:   { memory: "48Gi", nvidia.com/gpu: "1" }
            volumeMounts:
              - { name: dshm, mountPath: /dev/shm }
        volumes:
          - name: dshm
            emptyDir: { medium: Memory, sizeLimit: 4Gi }
---
apiVersion: v1
kind: Service
metadata:
  name: vllm-gpu-svc
  namespace: llm
spec:
  type: ClusterIP
  selector:
    leaderworkerset.sigs.k8s.io/name: vllm-gpu
    role: leader                       # 리더 파드(엔드포인트)만 노출
  ports:
    - port: 80
      targetPort: 8080
EOF

kubectl apply -f lws-vllm-gpu.yaml
kubectl -n llm wait --for=condition=Ready pod/vllm-gpu-0 --timeout=20m
kubectl -n llm exec vllm-gpu-0 -- ray status | grep node_      # 노드 2개
kubectl -n llm logs vllm-gpu-0 | grep -E "Worker_PP0|Worker_PP1" | tail -2
```
* `LWS_LEADER_ADDRESS`, `LWS_GROUP_SIZE`는 LWS 컨트롤러가 파드에 자동으로 넣는 환경 변수다. 그래서 리더와 워커가 서로를 찾는다.
* Ray: vLLM 공식 이미지(v0.33.0)와 CPU 이미지(v0.36.0) 모두 Ray를 포함하지 않아 기동할 때 설치한다. 운영에서는 Ray를 넣은 이미지를 미리 빌드해 ECR에 두는 것이 좋다.
* `--distributed-executor-backend ray`: 빼면 vLLM이 로컬 멀티프로세스 실행기로 PP=2를 한 파드 안에서 띄우려다 실패한다.
* 결과: 로그에 `Worker_PP0`(리더 파드)와 `Worker_PP1`(워커 파드 IP)이 함께 찍히고, 리더가 Ready가 되기까지 약 8분(노드 기동, Ray 설치, 모델 로드, CUDA graph 캡처) 걸렸다. Karpenter는 두 파드를 GPU 여러 장짜리 노드(g7.12xlarge) 1대에 함께 올렸다. 노드를 나누려면 podAntiAffinity를 추가한다.

### 6. 큰 모델로 키울 때 ###
구조는 그대로 두고 아래만 바꾼다.
```
# 1) 리소스: 파드(노드)당 GPU 수
resources:
  limits:
    nvidia.com/gpu: "8"

# 2) 노드 선택: GPU 8장 인스턴스를 고른다
nodeSelector:
  node.kubernetes.io/instance-type: p5.48xlarge

# 3) vLLM serve 인자
#    총 GPU = tensor_parallel_size × pipeline_parallel_size
#    예) 100B를 2노드 × 8GPU로:
--tensor-parallel-size 8              # 노드 안의 GPU 수
--pipeline-parallel-size 2            # 노드 수 = LWS size
```
* 노드 간 통신: 파이프라인 단계 사이의 활성값은 노드 사이로 전달되므로 EFA가 있는 인스턴스를 쓴다(3장 EFA 활성화 참고).
* 모델 로딩 시간: 100B급은 가중치만 수백 GB라 다운로드에 1시간 이상 걸릴 수 있다. 4장처럼 S3 + Run:ai Model Streamer로 읽거나 FSx for Lustre에 캐싱한다.

### 7. 짚어 둘 점 ###
* 보안: Service는 ClusterIP라 클러스터 안에서만 접근할 수 있다. 추론 엔드포인트에는 인증이 없으므로 외부에 노출할 때는 5장의 LiteLLM이나 ALB + 인증을 앞에 둔다.
* 작은 모델: 1B 이하 모델은 GPU 한 장에 충분히 들어간다. 파이프라인 병렬로 나누면 단계 사이 통신 때문에 오히려 느려질 수 있으므로, 멀티노드 구조는 모델이 한 노드에 들어가지 않을 때만 쓴다.

### 8. 정리 ###
```
kubectl delete -f lws-vllm-gpu.yaml
kubectl delete -f lws-vllm-cpu.yaml
kubectl delete namespace llm
kubectl delete nodepool cpu-arm64
kubectl delete ec2nodeclass cpu
```

## 레퍼런스 ##

* https://aws.github.io/graviton/machinelearning/vllm.html
* https://lws.sigs.k8s.io/docs/
* https://docs.vllm.ai/en/latest/deployment/frameworks/lws.html
