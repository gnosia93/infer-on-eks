## NVIDIA 데이터센터 & 워크스테이션 GPU 사양 ##

| 구분 | NVIDIA H100 (SXM) | NVIDIA RTX PRO 6000 Blackwell Server | NVIDIA A100 (80GB) | NVIDIA A100 (40GB) | NVIDIA L40S | NVIDIA RTX 6000 Ada |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **아키텍처** | Hopper | Blackwell | Ampere | Ampere | Ada Lovelace | Ada Lovelace |
| **Tensor Core 세대** | **4세대** (528개) | **5세대** (752개) | **3세대** (432개) | **3세대** (432개) | **4세대** (568개) | **4세대** (568개) |
| **지원 데이터 타입** | FP64, FP32, TF32, FP16, BF16, **FP8**, INT8 | FP64, FP32, TF32, FP16, BF16, **FP8, FP6, FP4**, INT8 | FP64, FP32, TF32, FP16, BF16, INT8, INT4, Binary | FP64, FP32, TF32, FP16, BF16, INT8, INT4, Binary | FP32, TF32, FP16, BF16, **FP8**, INT8, INT4 | FP32, TF32, FP16, BF16, **FP8**, INT8, INT4 |
| **FP8 연산 성능 (Dense)** | **1,979 TFLOPS** | **~1,007.6 TFLOPS** (Sparse 2 PFLOPS) | 미지원 (FP16 312 TFLOPS) | 미지원 (FP16 312 TFLOPS) | **733 TFLOPS** (Sparse 1,466T) | **728.5 TFLOPS** (Sparse 1,457T) |
| **FlashAttention 가속** | **최적화 가속** (FA-2 / **FA-3** 완벽 지원) | **제한적** (FA-3 미지원, FA-3는 Hopper 전용 / FA-2 공식 지원 목록은 Ampere·Ada·Hopper) | **기본 가속** (FA-2까지 지원 / FA-3 미지원) | **기본 가속** (FA-2까지 지원 / FA-3 미지원) | **가속 지원** (FA-2 지원, FP16/BF16) | **가속 지원** (FA-2 지원, FP16/BF16) |
| **메모리 타입** | HBM3 | GDDR7 (ECC) | HBM2e | HBM2 | GDDR6 (ECC) | GDDR6 (ECC) |
| **VRAM 용량** | 80 GB | **96 GB** | 80 GB | 40 GB | 48 GB | 48 GB |
| **메모리 버스 폭** | 5,120-bit | 512-bit | 5,120-bit | 5,120-bit | 384-bit | 384-bit |
| **총 메모리 대역폭** | **3,350 GB/s** | **1,597~1,792 GB/s** | **2,039 GB/s** | **1,555 GB/s** | **864 GB/s** | **960 GB/s** |
| **H100 대비 대역폭** | 100% (기준) | 약 48~53% | 약 61% | 약 46% | 약 26% | 약 29% |
| **NVLink / MIG 지원** | NVLink O / MIG O | NVLink X / MIG 지원 | NVLink O / MIG O | NVLink O / MIG O | NVLink X / MIG X | NVLink X / MIG X |

![](https://github.com/gnosia93/infer-on-eks/blob/main/images/nvidia-gpu.jpg)


## flash attention ###

| 구분 | FlashAttention-1 | FlashAttention-2 | FlashAttention-3 | FlashAttention-4 |
| :--- | :--- | :--- | :--- | :--- |
| **발표 시기** | 2022년 | 2023년 | 2024년 | 2026년 |
| **주력 타겟 GPU** | Ampere (A100) | Ampere / Ada (A100, L40S) | Hopper (H100, H200) | Blackwell 데이터센터 (B200, GB200) |
| **핵심 해결 과제** | HBM 메모리 읽기/쓰기 병목 및 $O(N^2)$ 메모리 폭발 | 낮은 GPU 점유율 및 워프 간 공유 메모리 통신 비효율 | Tensor Core 대기 시간(동기 실행) 및 FP8 정확도 저하 | Tensor Core 대비 지수 연산·공유 메모리 대역폭 병목 |
| **주요 핵심 기술** | • SRAM 타일링(Tiling)<br>• Online Softmax<br>• 역전파 시 재계산(Recomputation) | • Non-matmul 연산 축소<br>• 루프 순서 변경 및 Q 분할 워프 최적화 | • TMA/WGMMA 비동기 중첩<br>• Producer/Consumer 워프 분리<br>• 블록 단위 FP8 지원 | • 5단계 완전 비동기 파이프라인<br>• FMA 지수 연산 에뮬레이션<br>• 조건부 리스케일링 생략 (~10x 감소) |
| **주요 성능 지표** | 표준 PyTorch 대비 **2~4배** 가속 | FA-1 대비 **약 2배** 가속<br>(GPU 활용률 50~70%) | H100 활용률 **최대 75%**<br>(FP16 740T / FP8 ~1.2 PFLOPS) | B200 **1,613 TFLOPS** (BF16)<br>(cuDNN 대비 1.3배, Triton 대비 2.7배) |
