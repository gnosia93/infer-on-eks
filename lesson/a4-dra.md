## MIG ##
nvidia-smi 명령어로 큰 GPU(A100 등)를 물리적 슬라이스로 직접 쪼개보는 과정을 수행합니다.


## DRA (Dynamic Resource Allocation) ##
방금 쪼개놓은 하드웨어 자원을 쿠버네티스 DRA 템플릿(ResourceClaimTemplate)이 어떻게 자동으로 감지하고, Pod에 착 달라붙게 서빙하는지 눈으로 확인합니다.
기존의 단순 개수 기반(nvidia.com/gpu: 1) 모델과 달리, DRA는 Kubernetes 1.34에서 GA(resource.k8s.io/v1)가 되었고 EKS에서는 **1.34 이상**에서 NVIDIA DRA 드라이버를 사용할 수 있습니다. GPU 모델·메모리 같은 속성으로 GPU를 골라 Pod에 할당할 수 있고, NVIDIA DRA 드라이버의 MPS, Time-slicing, Dynamic MIG 같은 공유 기능은 아직 알파(feature gate) 단계입니다.

* MPS / Time-slicing 실습: G5 또는 G6 인스턴스
* Hardware MIG 분할 실습: P4d 또는 P5 인스턴스


### NVIDIA DRA 드라이버 설치 ###
Kubernetes 스케줄러가 디바이스 정보를 인식(ResourceSlices 생성)하도록 NVIDIA DRA 드라이버를 헬름으로 배포합니다. EKS 최적화 AL2023 NVIDIA AMI에는 NVIDIA 드라이버와 container toolkit이 이미 설치되어 있으므로 드라이버를 따로 설치하지 않습니다. (AWS 문서 기준 0.4.1. 업스트림 최신 차트는 0.5.1(2026-10)이며 registry.k8s.io에 올라와 있습니다. 0.5.x로 올릴 때는 릴리스 노트의 "Upgrade from v0.4.1" 절을 확인하고 테스트한 뒤 바꿉니다. https://github.com/kubernetes-sigs/dra-driver-nvidia-gpu/releases)
```
helm install dra-driver-nvidia-gpu \
  oci://registry.k8s.io/dra-driver-nvidia/charts/dra-driver-nvidia-gpu \
  --version 0.4.1 \
  --create-namespace \
  --namespace nvidia \
  --set resources.computeDomains.enabled=false \
  --set gpuResourcesEnabledOverride=true
```
💡 배포 완료 후 kubectl get deviceclasses 명령을 내렸을 때 gpu.nvidia.com 디바이스 클래스가 조회되고, kubectl get resourceslice 로 GPU 노드의 ResourceSlice 가 보여야 합니다.

⚠️ DRA 드라이버와 NVIDIA device plugin(3장의 nvdp)을 같은 노드에서 함께 쓰면 GPU가 여러 Pod에 중복 할당될 수 있습니다. DRA 실습 노드에는 device plugin 이 배치되지 않도록 합니다.


### 자원 템플릿(ResourceClaimTemplate) 생성 ###
사용자가 무작정 GPU를 통째로 가져가지 않고, 원하는 스펙(예: 특정 메모리 크기 등)을 선언할 수 있는 템플릿을 배포합니다.

```
kubectl create namespace gpu-test
```

```
# gpu-template.yaml
apiVersion: resource.k8s.io/v1
kind: ResourceClaimTemplate
metadata:
  name: nvidia-gpu-template
  namespace: gpu-test
spec:
  spec:
    devices:
      requests:
      - name: my-gpu
        exactly:
          deviceClassName: gpu.nvidia.com
          count: 1
          selectors:
          - cel:
              expression: "device.capacity['gpu.nvidia.com'].memory.compareTo(quantity('16Gi')) >= 0"   # 최소 16GiB 이상 필터링
```

### 워크로드 Pod 배포 (DRA 연동) ###
컨테이너 resources에 개수를 적는 대신, Pod 의 resourceClaims 필드로 템플릿을 바인딩하고 컨테이너의 resources.claims 에서 그 이름을 참조합니다.
```
# gpu-pod.yaml
apiVersion: v1
kind: Pod
metadata:
  name: dra-gpu-inference-pod
  namespace: gpu-test
spec:
  containers:
  - name: cuda-container
    image: nvcr.io/nvidia/k8s/cuda-sample:vectoradd-cuda11.7.1
    resources:
      claims:                                   # ❌ 기존 nvidia.com/gpu 문법을 사용하지 않습니다.
      - name: gpu-claim
  resourceClaims:
  - name: gpu-claim
    resourceClaimTemplateName: nvidia-gpu-template   # 👈 위에서 만든 템플릿 지정
  tolerations:                                       # GPU 노드의 nvidia.com/gpu 테인트 허용
  - key: "nvidia.com/gpu"
    operator: "Exists"
    effect: "NoSchedule"
```

### 주의사항 ###
* 네임스페이스(Namespace) 제약: DRA 아키텍처 상 ResourceClaim 객체와 이를 사용하는 Pod는 반드시 동일한 네임스페이스에 존재해야 오류가 나지 않습니다.
* Karpenter 연동 유의: Karpenter는 1.15 버전부터 DRA를 지원하며, 동적 프로비저닝은 feature gate 를 켜야 합니다. 이 워크숍의 Karpenter 버전(1.8.1)은 DRA를 지원하지 않으므로, EKS 관리형 노드 그룹(MNG)으로 GPU 인스턴스 개수를 미리 고정해 두고 실습하는 것을 강력하게 권장합니다.

* 워크숍 참가자들이 실습할 구체적인 공유 시나리오(예: 하나의 GPU를 소형 LLM 추론 여러 개로 쪼개기 vs 대규모 모델 멀티 노드 훈련) 
