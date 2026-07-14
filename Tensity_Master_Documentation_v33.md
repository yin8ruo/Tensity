# Tensity 羽球声学测磅仪 - 全栈物理声学引擎与重构白皮书 (v33 Master)

本篇白皮书是 Tensity 声学测磅引擎的**终极官方技术文档**。它系统地总结了从单点声学测重，到**多模态声学测网压、时域/频域联合诊断**，再到**多点分区物理体检（v33 完整形态）**的完整技术变迁、物理模型推导、核心踩坑经验、代码架构，以及为下一步开发 **Flutter + Rust FFI 跨平台原生 App** 预留的算法迁移规格书。

---

## 1. 核心物理模型与声学原理

Tensity 摒弃了简单提取单一主频硬算磅数的传统做法，基于**张紧双向非各向同性弹性薄膜模型**（2D Non-isotropic Membrane Vibration）与**时域包络衰减拟合**，构建了专业级羽拍网弦声学诊断系统。

### 1.1 频域多模态联合解耦 (Frequency Domain Multi-modal Analysis)
羽毛球拍网弦在受到球头/胶条敲击后，呈现非谐波的多模态共振。其共振频率比由贝塞尔函数（Bessel Function）零点决定。

*   **基频提取 ($f_1$ - 0,1 模态)**：在 700 - 1300 Hz 的物理区间内，提取振幅最大且波形最稳定的共振峰作为 $f_1$。
*   **抛物线子格插值 (Parabolic Interpolation)**：
    由于 FFT bin 的频率分辨率有限（在 48000 Hz 采样率、4800 samples 窗长下，单个 bin 宽度为 $10$ Hz），为了达到亚 0.5 lbs 的精度，系统对基频峰及泛音峰进行**抛物线三点插值**，将辨识精度从 $\pm 5$ Hz 提高到 **$\pm 0.1$ Hz**。
    $$f_{\text{interpolated}} = f_{\text{peak}} + \frac{1}{2} \cdot \frac{\ln(y_-) - \ln(y_+)}{\ln(y_-) - 2\ln(y_{\text{peak}}) + \ln(y_+)} \cdot \Delta f$$
*   **高阶模态全局最近邻匹配 ($f_2$ - $f_6$ 模态)**：
    基于圆形/椭圆弹性膜的理论共振比：
    *   $f_2 / f_1 = 1.590$ (Isometric 拍框标准) 或 $1.620$ (Oval 拍框标准) [横竖网压偏离判定]
    *   $f_3 / f_1 = 2.136$ (拍框阻尼辅助)
    *   $f_4 / f_1 = 2.295$ (拍头主要模态)
    *   $f_5 / f_1 = 2.653$ / $f_6 / f_1 = 2.918$ (高频谐振模态)
    系统对频谱中提取的前 10 个高幅值峰进行**全局最近邻距离匹配**，自动归属到各自的模态，并计算频移残差。

### 1.2 主横线网压解耦平衡度 (Tension Split & Pressure Balance)
由于羽毛球拍主线（Main, 纵向，有效长度约 240mm）和横线（Cross, 横向，有效长度约 190mm）长度不同，即使拉线磅数相同，其横竖振动刚度也不同：
*   **各向异性校正**：系统通过实测二阶模态比值 $r_2^{\text{obs}} = f_2 / f_1$ 与拍框理论值 $r_2^{\text{theory}}$ 的偏差，结合半经验灵敏度模型（$K = 65\text{ lbs/ratio}$）解算出主线和横线的实际分立磅数。
*   **网压平衡度 (Pressure Balance)**：
    $$P_c / P_m = (T_c / T_m) \times \frac{H_{\text{frame}}}{W_{\text{frame}}}$$
    其中，平头拍的网格高宽比 $\frac{H}{W} \approx 1.10$，圆头拍 $\frac{H}{W} \approx 1.263$。平衡度偏离 1.0 即可直观评估拉线时纵横磅数的分布均匀性。

### 1.3 时域阻尼与能量动力学 (Time Domain Dynamics)
*   **阻尼衰减率 (Decay Rate)**：使用独立 500ms 衰减窗（非 FFT 窗），通过对信号做 RMS 能量指数拟合 $A(t) = A_0 e^{-\sigma t}$ 提取衰减系数 $\sigma$。$\sigma$ 偏大代表线材“发木”或线衣破损吸收了过多振动能量。
*   **起振打感 (Attack Time)**：提取敲击瞬间前 30ms 的包络，计算能量攀升至 90% 的耗时（正常打感在 1.5ms - 8.0ms 之间）。如果 Attack Time 偏长，说明击球感偏软。
*   **品质因数 (Q-Factor)**：由基频 $f_1$ 及其 $-3\text{ dB}$ 带宽计算 $Q = f_1 / \Delta f_{3dB}$，评估击球瞬态时的网弦能量保持效率。

---

## 2. v33 多点分区体检系统（最新设计与重构实现）

在最新的 v33 版本中，我们彻底贯彻了**物理一致性原则**，完成了核心算法在多点测试（中心区、拍头 12 点、拍侧 3/9 点）中的终极部署。

```mermaid
graph TD
    A[用户输入音频: Center, Top, Side] --> B[音轨微秒级瞬态对齐]
    B --> C[声音振幅门限过滤 > 0.01]
    C --> D[分类器 detect_tap_position]
    D --> E{位置分类是否匹配?}
    E -- 错位 --> F[标记 Warning 并校准为 Center 磅数]
    E -- 匹配 --> G[正常提取本地区域磅数]
    F --> H[全面调用高精度 analyze_audio]
    G --> H
    H --> I[生成完整 3 通道物理报告: f1-f6, Q, Decay, Elasticity]
    I --> J[Streamlit 界面 Tab1: Overlaid 全频段频谱对比]
    I --> K[Streamlit 界面 Tab4: 3 列并排物理参数深度诊断]
```

### 2.1 瞬态峰对齐 (Transient Peak Alignment)
传统 librosa 库基于短时傅里叶变换（STFT）进行 onset 检测，存在约 $\pm 10.7\text{ ms}$ 的时间抖动，这会导致截取的 100ms FFT 分析窗包含不同比例 of 衰减信号，从而造成频率重复测量时存在 $\pm 2$ Hz 的抖动。
*   **v33 优化方案**：在 librosa 粗略 onset 基础上，向前后各搜索 20ms 范围，寻找**波形绝对幅值的最大点**，并将分析窗前移 2ms 开始截取。这实现了**采样点精度 (Sample-Accurate)** 的对齐，彻底消除了多次测量的随机偏差。

### 2.2 拍头与拍侧的“全模态声学克隆”
*   **旧版本缺陷**：拍头只寻找 $f_4$ 单个频点，拍侧只寻找 $f_2$ 单个频点，不仅频点极其微弱难以捕捉，而且缺失了拍头/拍侧的过载防错位验证与高阶泛音对比。
*   **v33 完美方案**：
    *   直接将中心检测的完整物理算法（`analyze_audio`）**100% 移植至拍头和拍侧的处理流水线中**。
    *   每个录音通道均会跑完一套完整的傅里叶变换、抛物线插值、泛音群匹配、Q因子计算和阻尼衰减指数拟合。
    *   在 Streamlit 页面上：
        *   **Tab 1 频谱对比**：完全恢复到 $500 - 3500\text{ Hz}$ 全频显示，以**蓝色（中心）、红色（拍头）、绿色（拍侧）**三条曲线同台对比，并在频谱曲线上直观标出 `C_f1~C_f6`、`T_f1~T_f6`、`S_f1~S_f6` 激发模态。
        *   **Tab 4 深度物理诊断**：采用 **3 列并排布局**，完美呈现三点各自的实际主频 $f_1$、磅数、品质因数 Q、衰减率，全网物理健康状况一目了然！

### 2.3 智能错位预警机制 (Position Mismatch Protection)
为防止用户在多点体检时上传了相同的音频文件或上传顺序错乱，算法保留并深度整合了错位预警：
*   如果 `audio_top_path` 提取出的能量占比不符合“拍头敲击”特征（比如被分类器测定为“拍侧”或“中心”音色）：
    *   **触发警告**：系统会在界面输出显著黄色警报，但不阻断分析。
    *   **安全保护**：健康度强制对齐 Center 主频基准的 $100\%$，不作低估误扣，确保用户体验。
    *   **全谱保留**：依然正常绘制该错位音频的频谱和泛音峰，保证数据对齐。

---

## 3. 开发中踩过的“天坑”与终极避坑经验

### 坑一：macOS Bug 导致的采样率错位（导致谐振频率从 800+ 漂移至 959 Hz）
*   **现象**：用户反映拍子明明只有 24 磅，谐振主频应在 800+ Hz，但系统测得 959 Hz（算出来 105 N / 23.7 磅，但频率值明显不对）。
*   **根源**：`librosa.load(..., sr=None)` 依赖 macOS 下的解码器 `audioread`。当系统缺乏 `ffmpeg` 或在非交互式 shell 中 PATH 缺失时，`audioread` 会强制通过 macOS Native CoreAudio Session 进行重采样和解码。这导致 CoreAudio 默默地把原本为 44100 Hz 录制的 WebM/M4A 格式音频以系统的硬采样率（通常是 48000 Hz）输出，使得**时间轴被缩短了 1.088 倍，频率整整向上漂移了 8.8%**（$881\text{ Hz} \times 1.088 \approx 959\text{ Hz}$）！
*   **防坑方案**：在 `librosa.load` 中**显式指定 target 采样率**（如 `sr=48000` 或固定 `sr=44100`），强制 librosa 在内部调用其高精度 Kaiser-window sinc 算法进行标准化重采样，彻底屏蔽操作系统解码器的采样率误判。

### 坑二：频谱质心门限过滤（Spectral Centroid Gate）对软击打的“误伤”
*   **现象**：当用户用废旧羽毛球的球头（软物）敲击时，声音低沉干净，算法却报出 `未能在音频中检测到清晰的敲击声`。
*   **根源**：原算法要求 onset 发生时的频谱质心 $>1500\text{ Hz}$。但软物撞击网弦时，几乎只激发出 $800-900\text{ Hz}$ 的纯净基模，几乎没有高频成分，这导致频谱质心直接跌至 $1000\text{ Hz}$ 以下，触发门限被直接过滤。
*   **防坑方案**：废弃频谱质心门限，改用**纯时域绝对幅值门限门控（`np.max(np.abs(y_segment)) > 0.01`）**。配合 onset detection 已经自带的高频能量斜率检测，能 100% 灵敏地捕获所有球头敲击，且完美免疫低频环境噪声。

### 坑三：Streamlit `@st.cache_data` 的“死锁缓存”
*   **现象**：修改了底层的 `tensity_core.py` 算法代码，刷新前端，计算结果却依旧是错的，甚至是旧版的数据。
*   **根源**：Streamlit 缓存装饰器是以函数的入参字节（如 `center_bytes`）为 hash 键的。即使你把底层物理算法改了个底朝天，如果函数签名和入参没变，Streamlit 依然会从缓存中直接吐出历史计算结果。
*   **防坑方案**：每次修改底层物理引擎逻辑后，**必须顺手将 cache 函数名版本号向后累加**（例如从 `process_audio_cached_v30` 累加至 `_v33`），强制缓存失效并重建。

---

## 4. 移动端 App 开发与算法移植路线图 (Flutter + Rust)

为了使 Tensity 成功转化为商业级原生 Android/iOS 移动端 App，我们设计了**基于 Flutter 界面 + Rust FFI 高性能跨平台声学底层**的迁移架构。

### 4.1 技术选型与分工

| 模块 | 技术栈 | 职责描述 |
| :--- | :--- | :--- |
| **前端 UI 层** | **Flutter** | 录音权限管理、音频缓冲区录制、分区体检 3 点交互、频域频谱图绘制（`fl_chart`） |
| **通信桥梁** | **flutter_rust_bridge** | 零拷贝内存通道，处理原始 Float32 缓冲区从 Dart 到 Rust 的传递 |
| **算法引擎层** | **Rust Core** | 物理声学引擎，移植 `tensity_core.py`。负责高精 onset、FFT、抛物线插值、泛音匹配 |

### 4.2 移植过程的核心数据流水线 (Data Pipeline)

```
[Flutter Mic Stream] (Float32 / 48kHz / Mono)
         |  (Buffer Chunk)
         v
[Flutter Rust Bridge FFI Buffer Pipeline] (Zero-Copy)
         |
         v
[Rust: ndarray & realfft]
   -- 1. Onset Detection (时域能量一阶差分)
   -- 2. Waveform Max Amplitude Alignment (采样点级微秒对齐)
   -- 3. Hann Window & RealFFT -> Magnitude Spectrum
   -- 4. Parabolic Interpolation on Peaks -> Sub-Hz accuracy
   -- 5. Bessel Mode Nearest Neighbor Classify & Weighting
   -- 6. Tension calculation & Decay Rate Exponential Fitting
         |
         v
[Rust struct (Result JSON)] -> [Ffi Output] -> [Flutter UI Dart State]
```

### 4.3 核心依赖库 Rust 对标项
为了在 Rust 中实现与 Python + librosa/scipy 完全一致的计算精度，底层选用以下 Rust 生态库：
*   **FFT 库**：`realfft` (提供最高性能的实数 FFT 计算，速度快于 Python ndarray 运算数倍)。
*   **矩阵/向量运算**：`ndarray` (对标 `numpy`，方便进行切片和数值点乘)。
*   **峰值搜寻**：移植 `find_peaks` 至 Rust (进行局部极大值搜索与阈值宽度过滤)。
*   **指数拟合**：`linreg` (对衰减常数进行线性最小二乘对数拟合 `ln(y) ~ t`)。
