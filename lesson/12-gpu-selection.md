## NVIDIA 데이터센터 & 워크스테이션 GPU 사양 ##

| 구분 | NVIDIA H100 (SXM) | NVIDIA RTX PRO 6000 Blackwell Server | NVIDIA A100 (80GB) | NVIDIA A100 (40GB) | NVIDIA L40S | NVIDIA RTX 6000 Ada |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **아키텍처** | Hopper | Blackwell | Ampere | Ampere | Ada Lovelace | Ada Lovelace |
| **Tensor Core 세대** | **4세대** (528개) | **5세대** (752개) | **3세대** (432개) | **3세대** (432개) | **4세대** (568개) | **4세대** (568개) |
| **지원 데이터 타입** | FP64, FP32, TF32, FP16, BF16, **FP8**, INT8 | FP64, FP32, TF32, FP16, BF16, **FP8, FP6, FP4**, INT8 | FP64, FP32, TF32, FP16, BF16, INT8, INT4, Binary | FP64, FP32, TF32, FP16, BF16, INT8, INT4, Binary | FP32, TF32, FP16, BF16, **FP8**, INT8, INT4 | FP32, TF32, FP16, BF16, **FP8**, INT8, INT4 |
| **FP8 연산 성능 (Dense)** | **1,979 TFLOPS** | **~1,007.6 TFLOPS** (Sparse 2 PFLOPS) | 미지원 (FP16 312 TFLOPS) | 미지원 (FP16 312 TFLOPS) | **733 TFLOPS** (Sparse 1,466T) | **728.5 TFLOPS** (Sparse 1,457T) |
| **FlashAttention 가속** | **최적화 가속** (FA-2 / **FA-3** 완벽 지원) | **최적화 가속** (FA-2 / **FA-3** 및 FP4 지원) | **기본 가속** (FA-2까지 지원 / FA-3 비효율) | **기본 가속** (FA-2까지 지원 / FA-3 비효율) | **가속 지원** (FA-2 및 FP8 지원) | **가속 지원** (FA-2 및 FP8 지원) |
| **메모리 타입** | HBM3 | GDDR7 (ECC) | HBM2e | HBM2e | GDDR6 (ECC) | GDDR6 (ECC) |
| **VRAM 용량** | 80 GB | **96 GB** | 80 GB | 40 GB | 48 GB | 48 GB |
| **메모리 버스 폭** | 5,120-bit | 512-bit | 5,120-bit | 5,120-bit | 384-bit | 384-bit |
| **총 메모리 대역폭** | **3,350 GB/s** | **1,597~1,792 GB/s** | **2,039 GB/s** | **1,555 GB/s** | **864 GB/s** | **960 GB/s** |
| **H100 대비 대역폭** | 100% (기준) | 약 48~53% | 약 61% | 약 46% | 약 26% | 약 29% |
| **NVLink / MIG 지원** | NVLink O / MIG O | NVLink X / MIG 지원 | NVLink O / MIG O | NVLink O / MIG O | NVLink X / MIG X | NVLink X / MIG X |

![](https://github.com/gnosia93/infer-on-eks/blob/main/images/nvidia-gpu.jpg)
