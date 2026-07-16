# 🏸 Tensity Pro - Smart Badminton String Tension Analyzer

[📄 中文说明](#-tensity-pro---智能羽毛球拍测磅与形变诊断系统) | [📄 English Version](#-tensity-pro---smart-badminton-string-tension-diagnostic-application)

---

## 🏸 Tensity Pro - 智能羽毛球拍测磅与形变诊断系统

Tensity Pro 是一款高精度的羽毛球拍测磅与线床结构健康度诊断应用。它结合了**高精度声学频谱分析 (FFT)**、**基于 Rust 实现的二维椭圆膜瑞利-里兹 (Rayleigh-Ritz) 简正模态物理引擎**，并通过高性能 FFI 双端绑定了 **Flutter UI** 交互前端。

### 📥 预编译安装包下载 (Quick Download)
如果您不想自己配置编译环境，可以直接前往 [**Releases 页面**](https://github.com/yin8ruo/Tensity/releases) 下载打包好的 `.apk` 安装包直接安装使用！
- **`app-arm64-v8a-release.apk`**：推荐 99% 的现代安卓设备下载（优化打包，体积仅约34.5MB）。
- **`app-armeabi-v7a-release.apk`**：兼容旧款安卓设备。

---

### 📐 物理学模型与科学原理

Tensity Pro 摆脱了传统测磅应用的一维频率-张力线性推演。我们将其建模为**张力状态下的二维椭圆膜振动**。

#### 1. 整体平均磅数计算 ($f_1(0,1)$ 简正模态)
球拍弦面整体平均张力主要决定了圆形对称基音模式 $S_1(0,1)$，对应基频 $f_1$：
$$f_1 \approx \frac{2.4048}{2\pi} \sqrt{\frac{T_{\text{avg}}}{\mu \cdot h_{\text{eff}} \cdot w_{\text{eff}}}}$$
其中：
- $T_{\text{avg}}$ 是横竖弦的整体折合平均张力。
- $\mu$ 是羽线线密度（算法内置了 Yonex BG65, BG80 等主流弦线的真实线径质量数据库）。
- $h_{\text{eff}}$ 和 $w_{\text{eff}}$ 是拍框的有效高度和宽度。

#### 2. 横竖弦磅数解耦分析 ($f_2(1,1)$ 非对称简正模态)
基于瑞利-里兹变分法，当弦面张力各向异性（横线张力 $T_{\text{cross}} \neq$ 竖线张力 $T_{\text{main}}$）时，原本简并的非对称简正模态发生分裂。$f_2(1,1)$ 频率与基频 $f_1$ 的比值平方，与横竖磅数比值 $x = T_{\text{cross}} / T_{\text{main}}$ 呈高度非线性映射：
$$\left(\frac{f_2}{f_1}\right)^2 = A + B \cdot x$$
其中：
- $B = \left(\frac{h_{\text{eff}}}{w_{\text{eff}}}\right)^2$（由拍框扁平率决定的几何系数）。
- $A = r_{\text{theory}}^2 - B$，其中 $r_{\text{theory}}$ 是均等各向同性张力下的理论比值（平头拍为 1.590，圆头拍为 1.620）。

#### 3. 多点传感器融合求解器 (Multi-Point Fusion Solver)
由于非对称 $f_2(1,1)$ 模态的波节线（Node Line）正好纵向中分拍面，**敲击甜区（中点）时 $f_2$ 频峰在理论上是无法被激发的**。为此我们设计了多点融合测算方案：
1. **中点敲击**：获取最高信噪比的基频 $f_{1,\text{center}}$。
2. **拍侧敲击 (3/9点)**：避开波节线，最大限度激发并捕捉非对称模态 $f_{2,\text{side}}$。
3. **拍头敲击 (12点)**：检测拍头局部松弛度，计算局部张力流失（Health %）。

#### 4. 对称峰 Fallback 自动补偿 ($f_4(0,2)$ 模态)
当用户仅进行了中点单次录音时，算法将自动转为利用高阶对称径向简谐模式 $f_4(0,2)$（理论比值 2.295）进行二维张力解耦，保障单次测量的横竖磅数物理支撑。

#### 5. 实际声学经验公式与张力衰减规律 (Empirical Rules & Tension Decay)
> [!NOTE]
> 以下列出的数据关系为羽球圈内常用的**线性经验公式（Rule of Thumb）**，适合玩家进行日常自测与心算对照。而 **Tensity Pro 核心引擎则使用了更为精密完整的 2D 二维张力解耦动力学模型**（融合了真实的线材线密度 $\mu$、拍框有效弦长 $L_{\text{eff}}$ 修正以及非对称模态分析），以确保在切换不同球拍及线径时输出绝对精度。

根据实测与社区统计，羽毛球弦面存在以下声学特性与物理张力衰减规律：
- **数据关系**：常规的 20-30 磅拉线，弦面共振基频通常落在 **1000 Hz ~ 1300 Hz** 之间。张力每变化 **1 磅**，对应频率约变化 **30 Hz**。
- **静置掉磅**：刚穿好线的前 24 小时内，由于线材在分子层面的自然拉伸（应力松弛），即使不打球也会流失 **1~2 磅**（对应频率下降 **30~60 Hz**）。
- **击打掉磅**：在实际打球几次后，受到动态敲击冲击，会进一步流失 **1~2 磅**（频率再降 **30~60 Hz**）。
- **影响因素**：初始设定磅数越高，掉磅越快；某些特定线材（如未进行合理预拉伸的粗线 BG65）更容易掉磅。此外，穿线机类型（如电子恒拉机 vs 机械重锤机）、拉线速度、夹具质量以及打结方式均会显著影响磅数的持久度。


---

### 🛠️ 编译与构建指南

#### 1. 环境准备
- **Flutter SDK**: v3.16.x 或更新版本
- **Rust Toolchain**: 通过 `rustup` 添加 Android 交叉编译 target：
  ```bash
  rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
  ```
- **flutter_rust_bridge_codegen**: 代码生成器（建议锁定 v2.12.0）
  ```bash
  cargo install flutter_rust_bridge_codegen --version 2.12.0
  ```

#### 2. 生成 FFI 绑定代码
如果您修改了 Rust 物理引擎 (`physics.rs`)，请重新生成 Dart 胶水层：
```bash
cd tensity_mobile
flutter_rust_bridge_codegen generate
```

#### 3. 编译发布包 (Android Split APK)
为了降低内置 FFmpeg 多编解码器导致的包体积，建议使用分包编译：
```bash
cd tensity_mobile
flutter build apk --release --split-per-abi
```
编译生成的 `.apk` 将位于 `build/app/outputs/flutter-apk/` 目录下。

---

### 🧪 开发者诊断模式 (WAV + JSON 导出)
App 内置了开发者诊断包导出通道。如果在某些拍子上检测出 $f_2$ 共振峰偏离等异常：
1. 在物理报告卡片下方点击 **"导出完整数据包"** 选择导出文件夹。
2. App 将会自动把无损 WAV 音频以及包含完整匹配特征峰和物理指标的 `tensity_analysis_result.json` 导出。
3. 您可以使用 `tensity_algo` 目录下的 Python 可视化工具进行回放与算法调试：
   ```bash
   cd tensity_algo
   source venv/bin/activate
   pip install -r requirements.txt
   streamlit run app.py
   ```

---

## 🏸 Tensity Pro - Smart Badminton String Tension Diagnostic Application

Tensity Pro is a high-precision badminton racquet string tension analyzer and diagnostics application. It leverages **Acoustic FFT processing**, a **2D Elliptical Membrane Rayleigh-Ritz solver in Rust**, and a **Flutter UI** bridged via high-performance FFI.

### 📥 Quick Download
If you just want to install and use the app on your Android device without compiling it from source:
👉 Go to the [**GitHub Releases**](https://github.com/yin8ruo/Tensity/releases) page to download the latest precompiled APK directly!
- **`app-arm64-v8a-release.apk`**: Optimized for 99% of modern Android devices (recommended).
- **`app-armeabi-v7a-release.apk`**: Compatible with older Android models.

---

### 📐 Scientific Principles & Physics Model

Tensity Pro moves beyond simple 1D frequency-to-tension heuristics. It solves the tension state of the string bed as a two-dimensional elliptical membrane under tension.

#### 1. Fundamental Tension Formula ($f_1 (0,1)$ Mode)
The overall tension of the racquet string bed is derived from the fundamental circular symmetric mode $S_1(0,1)$, representing the global vibration frequency $f_1$:
$$f_1 \approx \frac{2.4048}{2\pi} \sqrt{\frac{T_{\text{avg}}}{\mu \cdot h_{\text{eff}} \cdot w_{\text{eff}}}}$$
Where:
- $T_{\text{avg}}$ is the average tension of main and cross strings.
- $\mu$ is the linear mass density of the string (loaded from the integrated string profile database, e.g., Yonex BG65, BG80).
- $h_{\text{eff}}$ and $w_{\text{eff}}$ represent the effective height and width of the racquet frame.

#### 2. Main vs. Cross Tension Decoupling ($f_2 (1,1)$ Asymmetric Mode)
According to the Rayleigh-Ritz variational method, when the tension is anisotropic ($T_{\text{main}} \neq T_{\text{cross}}$), the degenerate asymmetric vibration modes split. The frequency ratio of the $f_2 (1,1)$ mode to the fundamental $f_1$ varies with the ratio of cross-to-main tension ($x = T_{\text{cross}} / T_{\text{main}}$):
$$\left(\frac{f_2}{f_1}\right)^2 = A + B \cdot x$$
Where:
- $B = \left(\frac{h_{\text{eff}}}{w_{\text{eff}}}\right)^2$ (dependent on frame aspect ratio).
- $A = r_{\text{theory}}^2 - B$, where $r_{\text{theory}}$ is the theoretical frequency ratio under isotropic tension (e.g., $1.590$ for Isometric, $1.620$ for Oval frames).

#### 3. Multi-Point Sensor Fusion Solver
To resolve the physical node limitation where the asymmetric $f_2$ mode has a node line crossing the center of the racquet (making it hard to excite by center taps alone), Tensity Pro implements a **multi-point sensor fusion solver**:
1. **Center Tap**: Captures the fundamental $f_1$ frequency at maximum signal-to-noise ratio.
2. **Side Tap (3/9 o'clock)**: Specifically excites the asymmetric $f_2 (1,1)$ mode at its anti-node, allowing the engine to extract $f_2$ with high confidence.
3. **Top Tap (12 o'clock)**: Detects local structural tension loss near the top frame.

#### 4. Symmetric Peak Fallback ($f_4 (0,2)$ Mode)
If only a center tap is recorded, the engine automatically falls back to the higher-order symmetric radial mode $f_4 (0,2)$ (theoretical ratio $2.295$) to estimate the 2D tension split.

#### 5. Empirical Rules & Tension Decay
> [!NOTE]
> The relationships listed below are **linear empirical rules of thumb** commonly used by the badminton community for quick self-testing and mental estimation. **Tensity Pro's core engine uses a far more rigorous 2D tension decoupling dynamics model** (incorporating actual string linear density $\mu$, effective length $L_{\text{eff}}$ corrections, and asymmetric mode analysis) to ensure absolute measurement accuracy across different racquets and string gauges.

According to experimental tests and community data, the string bed of a badminton racquet follows these acoustic and physical tension decay patterns:
- **Tension to Frequency**: For typical tensions between 20 and 30 lbs, the fundamental frequency $f_1$ falls in the **1000 Hz to 1300 Hz** range. A **1 lb change in tension results in roughly a 30 Hz change** in frequency.
- **Static Decay**: Within the first 24 hours of restringing, the string bed naturally loses **1 to 2 lbs** (dropping **30 to 60 Hz**) due to molecular stress relaxation, even if the racquet is not played with.
- **Dynamic Decay**: After a few hours of play, dynamic impacts cause the tension to drop by an additional **1 to 2 lbs** (dropping another **30 to 60 Hz**).
- **Influencing Factors**: Higher initial tensions decay faster. Certain strings (like thick, un-pre-stretched Nylon BG65) are more prone to rapid relaxation. Additionally, stringing machine type (electronic constant-pull vs. mechanical drop-weight), pulling speed, clamp quality, and knot tying all affect tension retention.


---

### 📦 Project Directory Structure

```
Tensity/
├── tensity_mobile/          # Flutter Mobile Application
│   ├── lib/                 # Dart UI & State Management (main.dart)
│   └── rust/                # Core Physics Engine in Rust (physics.rs)
│       └── src/api/         # Exposed FFI binding functions
├── tensity_algo/            # Python / Streamlit Algorithm Testbench
│   ├── tensity_core.py      # Python reference implementation of the physics engine
│   └── app.py               # Streamlit web visualizer for WAV signal debugging
└── README.md                # This document
```

---

### 🛠️ Build & Compilation Instructions

#### 1. Prerequisites
- **Flutter SDK**: v3.16.x or newer
- **Rust Toolchain**: `rustup` with targets for Android/iOS:
  ```bash
  rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
  ```
- **flutter_rust_bridge_codegen**: Command-line generator
  ```bash
  cargo install flutter_rust_bridge_codegen --version 2.12.0
  ```

#### 2. Generating FFI Bindings
If you modify the Rust engine code (`physics.rs`), regenerate the Dart bindings:
```bash
cd tensity_mobile
flutter_rust_bridge_codegen generate
```

#### 3. Compiling the App (Android Split APK)
To compile optimized production packages and reduce the size overhead of the FFmpeg binary:
```bash
cd tensity_mobile
flutter build apk --release --split-per-abi
```
This produces three architecture-specific APKs under `build/app/outputs/flutter-apk/`, with the `arm64-v8a` version optimized to ~34.5MB.

---

### 🧪 Developer Diagnostics Mode

Tensity Pro includes a built-in diagnostic package exporter in the physical report section. If you encounter abnormal frequency matching or ambient noise issues:
1. Tap **"导出完整数据包"** to select a local directory.
2. The app will save the raw unlossy recordings (`tensity_center.wav`, `tensity_side.wav`, etc.) along with the complete calculation metadata in `tensity_analysis_result.json`.
3. Load the exported WAV files into the `tensity_algo` Python visualizer for offline signal debugging:
   ```bash
   cd tensity_algo
   source venv/bin/activate
   pip install -r requirements.txt
   streamlit run app.py
   ```
