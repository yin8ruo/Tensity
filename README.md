# 🏸 Tensity Pro - Smart Badminton String Tension Diagnostic Application

Tensity Pro is a high-precision badminton racquet string tension analyzer and diagnostics application. It leverages **Acoustic FFT processing**, a **2D Elliptical Membrane Rayleigh-Ritz solver in Rust**, and a **Flutter UI** bridged via high-performance FFI.

---

## 📥 Quick Download (预编译安装包下载)

If you just want to install and use the app on your Android device without compiling it from source:
👉 Go to the [**GitHub Releases**](https://github.com/yin8ruo/Tensity/releases) page to download the latest precompiled APK directly!
- **`app-arm64-v8a-release.apk`**: Optimized for 99% of modern Android devices (recommended).
- **`app-armeabi-v7a-release.apk`**: Compatible with older Android models.

如果您不想自己配置编译环境，可以直接前往 [**Releases 页面**](https://github.com/yin8ruo/Tensity/releases) 下载打包好的 `.apk` 安装包直接安装使用！

---

## 📐 Scientific Principles & Physics Model

Tensity Pro moves beyond simple 1D frequency-to-tension heuristics. It solves the tension state of the string bed as a two-dimensional elliptical membrane under tension.

### 1. Fundamental Tension Formula ($f_1 (0,1)$ Mode)
The overall tension of the racquet string bed is derived from the fundamental circular symmetric mode $S_1(0,1)$, representing the global vibration frequency $f_1$:
$$f_1 \approx \frac{2.4048}{2\pi} \sqrt{\frac{T_{\text{avg}}}{\mu \cdot h_{\text{eff}} \cdot w_{\text{eff}}}}$$
Where:
- $T_{\text{avg}}$ is the average tension of main and cross strings.
- $\mu$ is the linear mass density of the string (loaded from the integrated string profile database, e.g., Yonex BG65, BG80).
- $h_{\text{eff}}$ and $w_{\text{eff}}$ represent the effective height and width of the racquet frame.

### 2. Main vs. Cross Tension Decoupling ($f_2 (1,1)$ Asymmetric Mode)
According to the Rayleigh-Ritz variational method, when the tension is anisotropic ($T_{\text{main}} \neq T_{\text{cross}}$), the degenerate asymmetric vibration modes split. The frequency ratio of the $f_2 (1,1)$ mode to the fundamental $f_1$ varies with the ratio of cross-to-main tension ($x = T_{\text{cross}} / T_{\text{main}}$):
$$\left(\frac{f_2}{f_1}\right)^2 = A + B \cdot x$$
Where:
- $B = \left(\frac{h_{\text{eff}}}{w_{\text{eff}}}\right)^2$ (dependent on frame aspect ratio).
- $A = r_{\text{theory}}^2 - B$, where $r_{\text{theory}}$ is the theoretical frequency ratio under isotropic tension (e.g., $1.590$ for Isometric, $1.620$ for Oval frames).

### 3. Multi-Point Sensor Fusion Solver
To resolve the physical node limitation where the asymmetric $f_2$ mode has a node line crossing the center of the racquet (making it hard to excite by center taps alone), Tensity Pro implements a **multi-point sensor fusion solver**:
1. **Center Tap**: Captures the fundamental $f_1$ frequency at maximum signal-to-noise ratio.
2. **Side Tap (3/9 o'clock)**: Specifically excites the asymmetric $f_2 (1,1)$ mode at its anti-node, allowing the engine to extract $f_2$ with high confidence.
3. **Top Tap (12 o'clock)**: Detects local structural tension loss near the top frame.

### 4. Symmetric Peak Fallback ($f_4 (0,2)$ Mode)
If only a center tap is recorded, the engine automatically falls back to the higher-order symmetric radial mode $f_4 (0,2)$ (theoretical ratio $2.295$) to estimate the 2D tension split.

---

## 📦 Project Directory Structure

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

## 🛠️ Build & Compilation Instructions

### 1. Prerequisites
- **Flutter SDK**: v3.16.x or newer
- **Rust Toolchain**: `rustup` with targets for Android/iOS:
  ```bash
  rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
  ```
- **flutter_rust_bridge_codegen**: Command-line generator
  ```bash
  cargo install flutter_rust_bridge_codegen --version 2.12.0
  ```

### 2. Generating FFI Bindings
If you modify the Rust engine code (`physics.rs`), regenerate the Dart bindings:
```bash
cd tensity_mobile
flutter_rust_bridge_codegen generate
```

### 3. Compiling the App (Android Split APK)
To compile optimized production packages and reduce the size overhead of the FFmpeg binary:
```bash
cd tensity_mobile
flutter build apk --release --split-per-abi
```
This produces three architecture-specific APKs under `build/app/outputs/flutter-apk/`, with the `arm64-v8a` version optimized to ~34.5MB.

---

## 🧪 Developer Diagnostics Mode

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
