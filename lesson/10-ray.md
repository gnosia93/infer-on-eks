
### vLLM ➕ Ray ###

vLLM은 기본 설정에서 단일 노드는 Python multiprocessing(`mp`), 멀티 노드는 Ray를 분산 런타임으로 씁니다. 멀티 노드도 `--distributed-executor-backend mp`와 `--nnodes`, `--node-rank`, `--master-addr`로 Ray 없이 띄울 수 있지만, 노드마다 vllm serve를 따로 실행해야 합니다([vLLM Parallelism and Scaling](https://docs.vllm.ai/en/latest/serving/parallelism_scaling.html)).
*	한 컴퓨터 안에 장착된 GPU 1번, 2번, 3번, 4번 사이의 통신은 NVIDIA가 제공하는 내부 드라이버(NVLink 등)를 vLLM이 직접 호출(TensorParallel 등)해서 제어할 수 있습니다.
*	즉, "한 장소 안에서 손을 잡는 법"은 vLLM도 알고 있습니다.

하지만 70B, 405B처럼 무지막지하게 큰 모델을 돌리기 위해 "A 컴퓨터의 GPU 2대와 B 컴퓨터의 GPU 2대를 묶어라"라고 하면, mp 백엔드에서는 각 노드의 프로세스를 사람이(또는 LWS 같은 도구가) 직접 띄워야 합니다. vLLM 자체에는 다음과 같은 클러스터 관리 기능이 없기 때문입니다.
* 다른 컴퓨터의 IP주소를 알아내어 헬스 체크를 하는 기능
* 다른 컴퓨터에 vLLM 일꾼 프로세스를 원격으로 띄워 주는 기능
* 네트워크 단절이나 노드 다운 시 복구(Failover)하는 기능

그래서 멀티 노드의 기본 런타임으로 Ray를 씁니다. Ray 클러스터가 떠 있으면 한 노드에서 vllm serve 한 번만 실행하면 됩니다.

> [!NOTE]
> 2026-12 테스트 기준으로 vLLM 공식 이미지(GPU v0.33.0, CPU v0.36.0)에는 Ray가 들어 있지 않아 따로 설치해야 하고, `--distributed-executor-backend ray`를 지정해야 Ray로 분산됩니다. CPU 백엔드는 Ray를 지원하지 않습니다(`current platform cpu does not support ray`). 실제 구성은 [LWS 가이드](10-lws.md)를 참고합니다.
* Ray의 역할 (하드웨어 가상화): 서로 다른 물리 노드(컴퓨터)들을 초고속 네트워크로 묶어, 마치 하나의 거대한 가상 컴퓨터처럼 만들어 줍니다. 리더가 워커에게 명령을 내릴 수 있는 통로(인프라)를 개척하는 것이죠.
* vLLM의 역할 (AI 추론 최적화): Ray가 그렇게 가상으로 묶어준 거대한 운동장 위에서, vLLM은 장기인 PagedAttention(메모리 효율화)과 Continuous Batching(추론 가속) 기술을 사용해 텐서 연산만 맹렬하게 수행합니다.

#### vLLM 파라미터와 Ray의 실제 협동 과정 ####
사용자가 vllm serve ... --tensor-parallel-size 2 --pipeline-parallel-size 2 라고 옵션을 주면 내부에서는 다음과 같은 연동이 일어납니다.

* 전략 수립 (vLLM): vLLM은 "아하, 총 4대의 GPU가 필요하겠구나. 2대씩 묶어서 내부 연산(TP)을 하고, 그 묶음 두 개를 서로 앞뒤 층(PP)으로 연결해야지!" 하고 머릿속으로 계산 설계를 마칩니다.
* 배치 및 구동 요청 (Ray): vLLM은 자기가 설계한 도면을 들고 Ray 클러스터에게 전달합니다. "Ray야, 나 방금 계산 끝났는데, 저기 멀리 있는 워커 노드들 GPU까지 포함해서 총 4군데에 내 분산 인스턴스(Worker Actor) 좀 심어줘."
* 인프라 제어 (Ray): Ray가 멀티 노드 네트워크를 타고 넘어가 각 파드의 GPU 자원을 확보한 뒤, vLLM 일꾼 프로세스들을 동적으로 띄워줍니다.
* 고속 통신 연결 (NCCL): 셋업이 끝나면, vLLM 일꾼들은 vLLM(torch.distributed)이 초기화한 NCCL 통신 그룹을 통해 TP와 PP 전략에 맞춰 빛의 속도로 행렬 데이터를 주고받으며 분산 추론을 시작합니다.




### Ray Architecture: 공유 메모리(Shared Memory)와 분산 객체 저장소(Distributed Object Store) ###
![](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/images/ray-arch.png)

Ray는 서로 다른 물리적 컴퓨터(노드)의 메모리를 진짜로 물리적으로 합치는 것은 아닙니다. 대신, "분산 객체 저장소(Distributed Object Store)"라는 영리한 가상화 레이어와 "초고속 네트워크(RPC/NCCL)"를 통해, 개발자가 느끼기에는 마치 하나의 거대한 메모리 공간(Single Shared Memory Space)을 쓰는 것처럼 착각하게 만드는 기술입니다.

#### 1. 노드 안의 초고속 통신: 플라즈마(Plasma) 저장소 ####
Ray가 설치된 모든 쿠버네티스 파드(Pod) 내부에는 Plasma라는 대용량 공유 메모리(Shared Memory) 엔진이 백그라운드에서 돌아갑니다.
* 호스트 메모리 공유: 한 파드 안에서 여러 개의 워커(Worker) 프로세스가 같은 대형 AI 모델 데이터나 텐서(Tensor)를 읽어야 할 때, 데이터를 복사(Copy)하지 않고 메모리 주소만 공유하는 Zero-copy 방식을 씁니다.
* 덕분에 같은 노드 내에서는 프로세스가 달라도 메모리 병목이 전혀 없이 빛의 속도로 데이터를 주고받습니다.

#### 2. 서로 다른 노드 간의 연결: 분산 객체 저장소 (Distributed Object Store) ####
진짜 마법은 서로 다른 쿠버네티스 노드(예: 노드 A의 파드 1과 노드 B의 파드 2) 사이에서 일어납니다. Ray는 노드마다 하나씩 있는 공유 메모리 객체 저장소를 ObjectRef로 연결합니다. 객체의 위치 같은 메타데이터는 그 ObjectRef를 만든 **owner 워커**가 관리합니다(GCS(Global Control Service)가 아님).
* 메모리 주소의 추상화 (ObjectRef): Ray에서는 메모리에 데이터를 올리면 실제 물리 주소 대신 고유한 ID인 ObjectRef를 발급합니다.
* 데이터가 어디 있든 상관없다: 노드 A에 있는 워커가 ObjectRef_XYZ라는 데이터가 필요해서 ray.get(ObjectRef_XYZ)을 호출하면, Ray가 owner에게 객체 위치를 확인합니다.
* "어, 그 데이터 노드 B의 객체 저장소(호스트 공유 메모리)에 있네?" 라고 판단하면, 노드 B에게 요청해 데이터를 가져옵니다. 개발자 코드에서는 그냥 옆방 메모리에서 꺼내 쓰는 것처럼 한 줄로 끝납니다.

### 3. 대규모 AI용 GPU 메모리 공유: NCCL(고속 도로) 통신 ###
GPU 메모리 연결은 LLM 분산 서빙과 학습에서 가장 중요합니다. 이때는 CPU를 거치지 않고 GPU끼리 직접 데이터를 주고받는 기술이 핵심입니다.
* GPU 간 통신에는 NVIDIA가 만든 NCCL(NVIDIA Collective Communications Library)을 씁니다. vLLM에서는 Ray가 아니라 vLLM(torch.distributed)이 NCCL을 초기화합니다.
* GPU 간에 대형 모델 파라미터를 주고받을 때 GPU(노드 A) ➡️ CPU ➡️ 네트워크 카드 ➡️ CPU ➡️ GPU(노드 B)처럼 여러 단계를 거치면 너무 느립니다.
* NCCL은 GPUDirect RDMA 기술 등을 사용해, 노드 A의 GPU 메모리에 있는 데이터를 네트워크 카드를 통해 노드 B의 GPU 메모리로 직접(Direct) 보내서 메모리 전송 지연 시간(Latency)을 극한으로 줄입니다.
