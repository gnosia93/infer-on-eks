# infer-on-eks

This practical engineering guide demonstrates how organizations can transition from costly commercial LLM APIs to self-hosted open-weight models on Amazon EKS without sacrificing latency or reliability. It provides a production-ready reference architecture powered by vLLM and TensorRT-LLM—covering KV cache-aware routing via LiteLLM and Envoy, cold-start reduction through SOCI parallel image pull and vLLM startup optimization, and proactive autoscaling with KEDA and Karpenter. Ultimately, you will learn how to maximize GPU utilization, enforce enterprise-grade security guardrails, and make data-driven infrastructure decisions through accurate GPU capacity sizing and TCO modeling.

![](https://github.com/gnosia93/infer-on-eks/blob/main/images/llm-infer-arch-1.png)


### 핵심 고려사항 (Key Considerations) ###

쿠버네티스 기반 LLM 추론은 vLLM 같은 고성능 엔진, 모델 크기에 맞춘 GPU 분할·병렬화, 도커 이미지와 분리한 가중치 로딩, 대기 요청·KV 캐시 기반 오토스케일링, 스트리밍과 프리픽스 인지 라우팅, LLM 전용 관측과 Multi-LoRA 서빙을 조합이다. 이를 통해 GPU 비용을 줄이면서 빠른 첫 토큰 응답(TTFT)을 확보하는 것이 핵심이다.

* 추론 엔진: transformers 기본 generate() 대신 Continuous Batching을 지원하는 vLLM을 기본으로 사용하고, 최대 성능이 필요하면 TensorRT-LLM을, 구조화 출력과 프롬프트 캐싱이 많은 RAG에는 SGLang을 검토한다.
* GPU 할당: GPU 1장에 들어가지 않는 모델은 TP로 여러 GPU를 묶고, 경량·임베딩·리랭커 모델은 MIG나 Time-Slicing으로 GPU를 나눠 쓴다. 노드 하나를 넘는 초대형 모델은 노드 안에서는 TP, 노드 사이에서는 PP를 적용합니다. 여기에 노드 간 고속 네트워크(AWS에서는 EFA, 온프레미스에서는 InfiniBand/RoCE)와 LWS·KubeRay 같은 분산 오퍼레이터가 필요하다.
* 가중치 로딩: 도커 이미지에는 추론 엔진만 넣고, 모델은 공유 스토리지에서 마운트한다. Run:ai Model Streamer나 노드 로컬 캐시로 콜드 스타트를 줄인다.
* 오토스케일링: CPU/메모리 기반 HPA 대신 KEDA와 Prometheus로 대기 요청 수와 KV 캐시 사용률을 기준 삼아 파드를 늘린다. (GPU 노드는 Karpenter 로 확장)
* 게이트웨이·라우팅: SSE 스트리밍을 위해 인그레스 타임아웃을 늘리고 버퍼링을 끈다. 해당 프롬프트의 KV 캐시를 이미 가진 파드로 요청을 보내는 프리픽스 인지 라우팅으로 TTFT를 줄인다.
* 관측·Multi-LoRA: TTFT, TPOT/ITL, DCGM GPU 지표를 수집하고 베이스 모델 하나에 고객용·직원용 LoRA 어댑터를 올려두고 요청 모델명에 따라 전환해 GPU 비용을 줄인다.
* 점진적이고 원활한 마이그레이션을 위해 LLM Gateway(예: LiteLLM)는 가중치 기반 분배와 세션 고정(Session Affinity)을 조합해 A/B 테스트를 구성할 수 있어야 하고, 트래픽 미러링으로 후보 모델을 사용자에게 노출하지 않는 섀도 테스트도 할 수 있어야 한다. 또한 가중치는 게이트웨이를 재시작하지 않고 바꿔 적용할 수 있어야 한다.

### llm-d 확장 (Prefill 과 Decode 의 분리) ###
현재 아키텍처(ALB + LiteLLM + Envoy + vLLM)는 별도의 무거운 분산 추론 플랫폼 없이 기존 Kubernetes와 AWS 표준 컴포넌트만으로 멀티턴 성능과 고가용성을 모두 확보할 수 있는 최적 및 최소의 아키텍처다. 향후 대규모 트래픽 대응을 위해 llm-d를 도입하게 될 경우, 다음과 같은 추가 구성과 이점이 따른다.
• 추가 필요 요소: Kubernetes Gateway API(추론 확장), LeaderWorkerSet 등 전용 컨트롤 플레인 설치와 노드 간 고속 KV Cache 전송을 위한 네트워크/캐시 스토리지 구성.
• 도입 시 장점: 각 파드의 실시간 GPU 캐시 상태를 직접 인식해 라우팅하고, 연산(Prefill)과 생성(Decode) 노드를 분리 운영할 수 있어 초장문 컨텍스트 및 대규모 AI 에이전트 환경에서 GPU 처리량을 극대화할 수 있다.

Prefill(입력 처리)은 GPU 연산력을, Decode(토큰 생성)는 메모리 대역폭을 주로 사용하는 정반대의 자원 특성을 가진다. 따라서 일반적인 챗봇 환경에서는 통합 운영이 유리하며, 수만~10만 토큰 이상의 방대한 문서를 동시에 입력받아 긴 입력 처리가 전체 답변 생성 속도를 지연시키는 초대규모·초장문 환경에서만 두 단계의 분리를 고려한다.



### _Basic_ ###

* [C1. VPC 생성하기](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/1-create-vpc.md)

* [C2. EKS 클러스터 생성하기](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/2-create-eks.md)

* [C3. GPU 스케줄링 설정](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/3-gpu.md)
  
* C4. vLLM - Gemma4-12B 모델 배포
  * [모델 선정 기준 (Bedrock -> Open Weight)](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/4-model-selection.md)
  * [모델 배포하기 - 디플로이먼트/서비스](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/4-vllm.md)
  * [모델 레이턴시 측정](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/4-vllm-latency.md)
    
* C5. 세션 / 트래픽 라우팅
  * [LiteLLM 배포하기](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/5-litellm.md)
  * [세션 ID 기반 Cache-Aware 라우팅 (Istio/Envoy Consistent Hashing)](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/5-istio.md)
  * [서비스 엔드 포인트 만들기 - ALB Ingress](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/5-alb-ingress.md)

* [C6. 콜드 스타트 최적화 (파드 기동 시간 단축)](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/6-optimize-cold-start.md) [기존 약 8분 -> 5분]
  * [S3 Express One Zone 기반 초고속 모델 로딩](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/6-optimize-s3.md) [-0.3초] 
  * [GPU 노드풀 최적화](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/6-optimize-nodepool.md) [-3분]
  * [vLLM 기동 시간 단축](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/6-optimize-vllm-launch.md) [-1분, 캐시가 있는 재시작 기준]
    
* C7. Headroom-based Proactive Scaling with KEDA (한계치에 도달하기 전에 미리 확보)
  * [Prometheus 설치하기](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/7-keda-prometheus.md)
  * [KEDA 설치 및 ScaledObject 생성](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/7-keda-install.md)
  * [vLLM 파드 스케일링 테스트](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/7-keda-autoscaling-test.md)

* [C8. vLLM Network Policy](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/8-cni-network-policy.md) 

* C9. LLM 성능 평가 및 보안
   * [promptfoo 로 모델 성능 평가하기](https://aws.amazon.com/ko/blogs/tech/bedrock-promptfoo-eval/)
   * [promptfoo LLM 보안 취약점 스캔](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/9-promptfoo-security.md)
   * [GPT-4o-mini/Gemini Flash/Gemma 4 31B 모델 벤치마크](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/promptfoo-llm-benchmark.md)

* [C10. LLM Guardrail](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/10-llm-guardrail.md)

* [C11. LLM Observability & LLMOps](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/11.llm-observability-llmops.md)

* [C12. GPU Selection](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/12-gpu-selection.md)

### _Advanced_ ###
      
* [C13. GPU 모니터링](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/11.gpu-monitoring.md)

* [C14. TensorRT-LLM](https://github.com/gnosia93/eks-agentic-ai/blob/main/lesson/10-tensorrt-inference.md)

* [C15. LeaderWorkerSet (LWS) & Ray 인프라](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/10-lws.md)
   * [ray 인프라](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/10-ray.md)

* C16. LLM 셀프 호스팅을 위한 GPU 용량 산정(Sizing) 및 TCO 분석
  * [모델별 GPU 사이징 및 비용 계산](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/model-gpu-sizing.md)
  * [GPU 메모리·대역폭 기반 토큰 처리량 계산](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/gpu-llm-throughput-calculation-guide.md)


### _EC2_ ###

* [LiteLLM 설치](lesson/ec2-litellm.md)
      
## Appendix ##
* [A1. Phased Model Migration via LiteLLM](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a1-litellm-phased-mig.md)
* [A2. EFA 모니터링](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a2-efa-observability.md)
* [A3. GPU 장애 가이드](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a3-gpu-trouble.md)
* [A4. MIG & DRA](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a4-dra.md)
* [A5. 디퓨전 서비스 아키텍처](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a5-difussion-async.md)
* [A6. 디퓨전 모델 평가와 선정](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a6.diffusion-model-selection.md)
* [A7. RAG](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a7.rag-pipeline.md)
* [A8. LiteLLM & Bedrock](https://github.com/gnosia93/infer-on-eks/blob/main/lesson/a8-litellm-proxy.md)

## 레퍼런스 ##

* AWS 공식 워크샵 - https://events.eksworkshop.com/workshops/genai/
* 대규모 서빙 예제 - https://github.com/aws-samples/sample-llm-inference-on-eks
