import streamlit as st
import numpy as np
import matplotlib.pyplot as plt
import matplotlib
matplotlib.rcParams['font.sans-serif'] = ['PingFang SC', 'Arial Unicode MS', 'Heiti TC', 'SimHei', 'sans-serif']
matplotlib.rcParams['axes.unicode_minus'] = False
from tensity_core import TensityCore
import os
import uuid
import tempfile

st.set_page_config(page_title="Tensity 测磅算法验证", layout="wide")

st.title("🏸 Tensity 测磅算法原型验证")
st.markdown("上传球拍敲击录音，验证频域提取与张力物理反演算法。")

# Initialize core
@st.cache_resource
def get_tensity_core_v5():
    return TensityCore()

core = get_tensity_core_v5()

@st.cache_data(show_spinner=False)
def process_audio_cached_v34(center_bytes, center_name, top_bytes, top_name, side_bytes, side_name, L_eff, mu, N, shape_type):
    import tempfile
    import uuid
    
    # Setup paths
    paths = {"center": None, "top": None, "side": None}
    
    try:
        # 1. Save Center Audio (Required)
        ext_c = os.path.splitext(center_name)[1]
        paths["center"] = os.path.join(tempfile.gettempdir(), f"tensity_c_{uuid.uuid4().hex}{ext_c}")
        with open(paths["center"], "wb") as f:
            f.write(center_bytes)
            
        # 2. Save Top Audio (Optional)
        if top_bytes and top_name:
            ext_t = os.path.splitext(top_name)[1]
            paths["top"] = os.path.join(tempfile.gettempdir(), f"tensity_t_{uuid.uuid4().hex}{ext_t}")
            with open(paths["top"], "wb") as f:
                f.write(top_bytes)
                
        # 3. Save Side Audio (Optional)
        if side_bytes and side_name:
            ext_s = os.path.splitext(side_name)[1]
            paths["side"] = os.path.join(tempfile.gettempdir(), f"tensity_s_{uuid.uuid4().hex}{ext_s}")
            with open(paths["side"], "wb") as f:
                f.write(side_bytes)
                
        # Debug copy to preserve files for analysis (only if TENSITY_DEBUG env var is set)
        if os.environ.get("TENSITY_DEBUG"):
            debug_dir = "/tmp/tensity_debug"
            os.makedirs(debug_dir, exist_ok=True)
            with open(os.path.join(debug_dir, "center" + ext_c), "wb") as df:
                df.write(center_bytes)
            if top_bytes and top_name:
                with open(os.path.join(debug_dir, "top" + ext_t), "wb") as df:
                    df.write(top_bytes)
            if side_bytes and side_name:
                with open(os.path.join(debug_dir, "side" + ext_s), "wb") as df:
                    df.write(side_bytes)

        # Initialize Core and pass calibration params
        core = TensityCore()
        core.L_eff = L_eff
        core.mu = mu
        core.N = N
        
        # Perform 3-point joint analysis
        result, err = core.analyze_multi_point(
            paths["center"], 
            paths["top"], 
            paths["side"], 
            shape_type
        )
        return result, err
        
    finally:
        for p in paths.values():
            if p and os.path.exists(p):
                os.remove(p)

L_eff = st.sidebar.slider("等效振动长度 L_eff (m)", min_value=0.20, max_value=0.35, value=0.264, step=0.001, format="%.3f")
mu = st.sidebar.number_input("线密度 μ (kg/m)", value=3.93e-4, format="%.2e")
N = st.sidebar.number_input("单向有效线数 N", value=22, step=1)

st.sidebar.markdown("---")
shape_type = st.sidebar.radio("拍框形状 (Shape Type)", ["平头拍 (Isometric)", "圆头拍 (Oval)"], help="平头拍（如弓剑、天斧）长宽比约为 1.26；传统圆头拍长宽比更大。这会修正方膜模型的基准参数。")

# Mode Switcher
st.markdown("### 🎛️ 运行模式选择")
test_mode = st.segmented_control(
    "运行模式",
    options=["🎯 甜区单点测试 (标准)", "🩺 线床分区多点体检 (高级)"],
    default="🎯 甜区单点测试 (标准)",
    label_visibility="collapsed"
)

center_bytes = None
center_name = None
top_bytes = None
top_name = None
side_bytes = None
side_name = None

if "🎯" in test_mode:
    st.markdown("上传敲击羽毛球拍线床的音频文件，或直接使用麦克风录制。系统将进行多模态分析，提取主横线张力、非谐性特征以及动态打感硬度。")
    col_upload, col_record = st.columns(2)
    with col_upload:
        uploaded_file = st.file_uploader("📂 选择音频文件 (wav, mp3, m4a)", type=['wav', 'mp3', 'm4a'])
    with col_record:
        recorded_file = st.audio_input("🎙️ 现场录制敲击声")
        
    active_file = recorded_file if recorded_file is not None else uploaded_file
    if active_file:
        center_bytes = active_file.getvalue()
        center_name = active_file.name
else:
    st.markdown("🩺 **多点分区体检模式**：请依次录制/上传敲击**甜区中心、拍头12点位置、拍侧3点或9点位置**的音频，评估线床不同区域的磅数损耗与老化塌陷。")
    
    c_col, t_col, s_col = st.columns(3)
    with c_col:
        st.markdown("**1. 中心点 (Center) - [必填]**")
        uc = st.file_uploader("中心音频", type=['wav', 'mp3', 'm4a'], label_visibility="collapsed")
        rc = st.audio_input("录制中心敲击", label_visibility="collapsed")
        active_c = rc if rc is not None else uc
        if active_c:
            center_bytes = active_c.getvalue()
            center_name = active_c.name
            
    with t_col:
        st.markdown("**2. 拍头12点 (Top) - [选填]**")
        ut = st.file_uploader("顶部音频", type=['wav', 'mp3', 'm4a'], label_visibility="collapsed")
        rt = st.audio_input("录制顶部敲击", label_visibility="collapsed")
        active_t = rt if rt is not None else ut
        if active_t:
            top_bytes = active_t.getvalue()
            top_name = active_t.name
            
    with s_col:
        st.markdown("**3. 拍侧3/9点 (Side) - [选填]**")
        us = st.file_uploader("侧边音频", type=['wav', 'mp3', 'm4a'], label_visibility="collapsed")
        rs = st.audio_input("录制侧边敲击", label_visibility="collapsed")
        active_s = rs if rs is not None else us
        if active_s:
            side_bytes = active_s.getvalue()
            side_name = active_s.name

if center_bytes is not None:
    st.info(f"正在进行联合分析... (已加载主音频: {center_name})")
    
    with st.spinner('进行时频声学处理 and 物理反演... (首次处理需数秒，后续修改参数将瞬间出结果)'):
        result_report, err = process_audio_cached_v34(
            center_bytes, center_name,
            top_bytes, top_name,
            side_bytes, side_name,
            L_eff, mu, N, shape_type
        )
        
    if err:
        st.error(err)
    else:
        st.success("分析完成！")
        if result_report.get("center_warning"):
            st.warning(result_report["center_warning"])
        # Extract base center result for layout compatibility
        result = result_report["center"]
        
        # 1. Show Main Results
        col1, col2, col3, col4 = st.columns(4)
        with col1:
            st.metric(label="综合磅数 (f1 直算)", value=f"{result['tension_lbs']:.1f} lbs")
        with col2:
            st.metric(label="多峰联合参考", value=f"{result['joint_tension_lbs']:.1f} lbs")
        with col3:
            st.metric(label="主频 (f1)", value=f"{result['f1']:.1f} Hz")
        with col4:
            st.metric(label="有效敲击", value=f"{result['hit_count']} 次")
            
        st.success(f"已自动提取音频中的 {result['hit_count']} 次敲击片段。主磅数基于 f1 直接计算，多峰联合参考值融合了高阶模态信息（供对比）。")

        # 1.1 Show Multi-Point Health metrics if multi-point mode was executed
        if result_report.get("is_multi_point", False):
            st.markdown("### 🩺 线床局部张力分布状况")
            
            if result_report.get("top_warning"):
                st.warning(result_report["top_warning"])
            if result_report.get("side_warning"):
                st.warning(result_report["side_warning"])
                
            col_mc, col_mt, col_ms = st.columns(3)
            with col_mc:
                st.metric(label="中心区张力", value=f"{result['tension_lbs']:.1f} lbs", delta="基准")
            with col_mt:
                top_health = result_report["top_health"]
                t_lbs = result_report["tension_top_lbs"]
                st.metric(
                    label=f"拍头区 (12点) | 健康度: {top_health:.0f}%",
                    value=f"{t_lbs:.1f} lbs",
                    delta=f"{t_lbs - result['tension_lbs']:.1f} lbs",
                    delta_color="normal"
                )
            with col_ms:
                side_health = result_report["side_health"]
                s_lbs = result_report["tension_side_lbs"]
                st.metric(
                    label=f"拍侧区 (3/9点) | 健康度: {side_health:.0f}%",
                    value=f"{s_lbs:.1f} lbs",
                    delta=f"{s_lbs - result['tension_lbs']:.1f} lbs",
                    delta_color="normal"
                )
        
        # 2. Plotting
        st.subheader("声学特征可视化")
        
        tab1, tab2, tab3, tab4 = st.tabs(["频域频谱图", "波形图", "拍框形状", "深度物理诊断"])
        
        with tab1:
            fig, ax = plt.subplots(figsize=(10, 4))
            
            # Plot center spectrum
            freqs_c = result['freqs']
            mags_c = result['mags']
            mags_c_norm = mags_c / np.max(mags_c) if np.max(mags_c) > 0 else mags_c
            ax.plot(freqs_c, mags_c_norm, color='#1f77b4', linewidth=1, label='中心 (Center)')
            
            # Matched peaks for Center
            for name, p_data in result.get('matched_peaks', {}).items():
                p = p_data["freq"]
                idx = np.argmin(np.abs(freqs_c - p))
                ax.scatter(p, mags_c_norm[idx], color='blue', s=35, zorder=5)
                ax.text(p, mags_c_norm[idx] + 0.02, f"C_{name.split()[0]}", fontsize=8, color='blue', ha='center')
            
            # Plot Top spectrum if present
            if result_report.get('top'):
                freqs_t = result_report['top']['freqs']
                mags_t = result_report['top']['mags']
                mags_t_norm = mags_t / np.max(mags_t) if np.max(mags_t) > 0 else mags_t
                ax.plot(freqs_t, mags_t_norm, color='#d62728', linewidth=1, alpha=0.7, label='拍头 (Top)')
                
                # Matched peaks for Top
                for name, p_data in result_report['top'].get('matched_peaks', {}).items():
                    p = p_data["freq"]
                    idx = np.argmin(np.abs(freqs_t - p))
                    ax.scatter(p, mags_t_norm[idx], color='red', s=35, zorder=5)
                    ax.text(p, mags_t_norm[idx] + 0.02, f"T_{name.split()[0]}", fontsize=8, color='red', ha='center')
                
            # Plot Side spectrum if present
            if result_report.get('side'):
                freqs_s = result_report['side']['freqs']
                mags_s = result_report['side']['mags']
                mags_s_norm = mags_s / np.max(mags_s) if np.max(mags_s) > 0 else mags_s
                ax.plot(freqs_s, mags_s_norm, color='#2ca02c', linewidth=1, alpha=0.7, label='拍侧 (Side)')
                
                # Matched peaks for Side
                for name, p_data in result_report['side'].get('matched_peaks', {}).items():
                    p = p_data["freq"]
                    idx = np.argmin(np.abs(freqs_s - p))
                    ax.scatter(p, mags_s_norm[idx], color='green', s=35, zorder=5)
                    ax.text(p, mags_s_norm[idx] + 0.02, f"S_{name.split()[0]}", fontsize=8, color='green', ha='center')
                
            # Reconstruct Bessel ratios and search parameters for visualization
            r2_theory = result['physics_report'].get('verification_data', {}).get('r2_theory', 1.590)
            bessel_ratios = {
                "f2 (1,1)": r2_theory,
                "f4 (0,2)": 2.295
            }
            
            # Draw expected theoretical mode lines
            f1 = result['f1']
            for name, ratio in bessel_ratios.items():
                expected_freq = f1 * ratio
                ax.axvline(expected_freq, color='darkgray', linestyle='--', linewidth=0.8, alpha=0.5)
                ax.text(expected_freq, 0.90, f"{name.split()[0]}理论", fontsize=7, color='gray', alpha=0.8, rotation=90, ha='right')
            
            ax.set_xlim(500, 3500)
            ax.set_ylim(0, 1.1)
            ax.set_xlabel("Frequency (Hz)")
            ax.set_ylabel("Normalized Magnitude")
            ax.set_title("频域频谱图 (Center, Top, Side 全频域多点声学特征对比)")
            ax.grid(True, alpha=0.3)
            ax.legend(loc='upper right')
            st.pyplot(fig)
            
        with tab2:
            fig2, ax2 = plt.subplots(figsize=(10, 4))
            waveform = result['waveform']
            time_axis = np.arange(len(waveform)) / result['sr']
            ax2.plot(time_axis, waveform, color='#2ca02c')
            ax2.set_xlabel("Time (s)")
            ax2.set_ylabel("Amplitude")
            ax2.set_title("敲击声音波形 (截取窗 0.1s)")
            ax2.grid(True, alpha=0.3)
            st.pyplot(fig2)
            
        with tab3:
            st.markdown("根据《理论推导.md》，现代羽毛球拍的**物理外框长宽比固定约为 0.85**（偏向平头等距）。但通过横纵线张力的差异化设计，优秀的穿线能使线床的**声学等效形状（甜区）**无限趋近于完美的圆膜。")
            st.markdown("圆膜的二阶模态峰比 $f_2 / f_1$ 理论标准值为 **1.594**。我们将通过实测峰比，推算出当前线床真正的**声学甜区形状**。")
            
            if "f2 (1,1)" in result['matched_peaks']:
                f2 = result['matched_peaks']["f2 (1,1)"]["freq"]
                R2 = f2 / f1
                
                st.markdown(f"**基频 f1**: {f1:.1f} Hz")
                st.markdown(f"**二阶模态 f2**: {f2:.1f} Hz")
                r2_theory = result['physics_report'].get('verification_data', {}).get('r2_theory', 1.590)
                st.markdown(f"**实测峰比 (f2 / f1)**: {R2:.3f} (当前拍型等磅基准: {r2_theory:.3f})")
                
                # Calculate acoustic aspect ratio
                # If R2 < r2_theory -> Cross tension dominates -> Horizontal stretch (wide oval), r_ac > 1.0
                # If R2 > r2_theory -> Main tension dominates -> Longitudinal stretch (tall oval), r_ac < 1.0
                r2_theory = result['physics_report'].get('verification_data', {}).get('r2_theory', 1.590)
                r_ac = 1.0 - (R2 - r2_theory) * 3.0
                r_ac = max(0.6, min(1.4, r_ac))
                
                if abs(r_ac - 1.0) < 0.05:
                    st.success("声学形状非常接近正圆！线床横纵张力配合极佳，甜区饱满。")
                elif r_ac < 1.0:
                    st.info("声学形状偏纵向拉伸（纵向张力过高或横向偏松）。")
                else:
                    st.warning("声学形状偏横向拉伸（横向张力过高或纵向掉磅严重）。")
                    
                # 1. Prepare realistic physical frame (Fixed geometric shape: Width/Length = 0.85)
                t = np.linspace(0, 2*np.pi, 200)
                geom_w = 0.85
                geom_h = 1.0
                x_frame = (geom_w / 2) * np.cos(t)
                y_frame = (geom_h / 2) * np.sin(t)
                
                # Apply isometric "flat top" deformation for the physical frame
                y_pos_mask = y_frame > 0
                y_frame[y_pos_mask] = y_frame[y_pos_mask] * (1 - 0.2 * (x_frame[y_pos_mask] / (geom_w/2))**2)
                
                # Draw Sweet Spot plot in a standalone figure
                fig3, ax3 = plt.subplots(figsize=(4, 5))
                ax3.plot(x_frame, y_frame, color='#34495e', linewidth=5, label='物理拍框 (外沿)') 
                ax3.fill(x_frame, y_frame, color='#f7f9f9', alpha=1.0)
                
                grid_steps = 10
                for i in range(1, grid_steps):
                    y_line = -geom_h/2 + i * geom_h/grid_steps
                    idx = np.argmin(np.abs(y_frame[:100] - y_line))
                    x_bound = np.abs(x_frame[idx])
                    ax3.plot([-x_bound, x_bound], [y_line, y_line], color='gray', linewidth=0.3, alpha=0.5)
                    x_line = -geom_w/2 + i * geom_w/grid_steps
                    if abs(x_line) < geom_w/2:
                        idx2 = np.argmin(np.abs(x_frame[50:150] - x_line))
                        y_bound = np.abs(y_frame[50+idx2])
                        ax3.plot([x_line, x_line], [-y_bound, y_bound], color='gray', linewidth=0.3, alpha=0.5)
                        
                sweet_spot_size = 0.5
                x_sweet = (sweet_spot_size * r_ac) * np.cos(t)
                y_sweet = (sweet_spot_size) * np.sin(t)
                ax3.fill(x_sweet, y_sweet, color='#e74c3c', alpha=0.3)
                ax3.plot(x_sweet, y_sweet, color='#c0392b', linewidth=2, linestyle='--', label='声学等效甜区')
                
                ax3.set_xlim(-0.6, 0.6)
                ax3.set_ylim(-0.6, 0.6)
                ax3.set_aspect('equal')
                ax3.axis('off')
                ax3.legend(loc='lower center', bbox_to_anchor=(0.5, -0.15), ncol=2, frameon=False, fontsize='small')
                ax3.set_title("物理拍框 vs 声学甜区可视化", pad=20)
                
                # Check mode for side-by-side or single rendering
                if result_report.get("is_multi_point", False):
                    col_plot1, col_plot2 = st.columns(2)
                    with col_plot1:
                        st.pyplot(fig3)
                    with col_plot2:
                        # Draw local tension heatmap
                        fig_heat, ax_heat = plt.subplots(figsize=(4, 5))
                        ax_heat.plot(x_frame, y_frame, color='#34495e', linewidth=5)
                        ax_heat.fill(x_frame, y_frame, color='#f7f9f9')
                        
                        for i in range(1, grid_steps):
                            y_line = -geom_h/2 + i * geom_h/grid_steps
                            idx = np.argmin(np.abs(y_frame[:100] - y_line))
                            x_bound = np.abs(x_frame[idx])
                            ax_heat.plot([-x_bound, x_bound], [y_line, y_line], color='gray', linewidth=0.3, alpha=0.3)
                            x_line = -geom_w/2 + i * geom_w/grid_steps
                            if abs(x_line) < geom_w/2:
                                idx2 = np.argmin(np.abs(x_frame[50:150] - x_line))
                                y_bound = np.abs(y_frame[50+idx2])
                                ax_heat.plot([x_line, x_line], [-y_bound, y_bound], color='gray', linewidth=0.3, alpha=0.3)
                                
                        # Color coding based on health
                        def get_health_color(val):
                            if val >= 90: return '#2ecc71'  # Green
                            if val >= 75: return '#f1c40f'  # Yellow
                            return '#e74c3c'  # Red
                            
                        c_color = '#2ecc71'
                        t_color = get_health_color(result_report["top_health"])
                        s_color = get_health_color(result_report["side_health"])
                        
                        # Draw region circles
                        ax_heat.add_patch(plt.Circle((0, 0.3), 0.12, color=t_color, alpha=0.6, zorder=4))
                        ax_heat.text(0, 0.3, f"顶部\n{result_report['tension_top_lbs']:.1f} lbs", ha='center', va='center', fontsize=8, color='black', weight='bold', zorder=5)
                        
                        ax_heat.add_patch(plt.Circle((0, 0), 0.14, color=c_color, alpha=0.6, zorder=4))
                        ax_heat.text(0, 0, f"中心\n{result['tension_lbs']:.1f} lbs", ha='center', va='center', fontsize=8, color='black', weight='bold', zorder=5)
                        
                        ax_heat.add_patch(plt.Circle((-0.23, 0), 0.11, color=s_color, alpha=0.6, zorder=4))
                        ax_heat.add_patch(plt.Circle((0.23, 0), 0.11, color=s_color, alpha=0.6, zorder=4))
                        ax_heat.text(-0.23, 0, "侧边", ha='center', va='center', fontsize=8, color='black', weight='bold', zorder=5)
                        ax_heat.text(0.23, 0, "侧边", ha='center', va='center', fontsize=8, color='black', weight='bold', zorder=5)
                        
                        ax_heat.text(0, -0.18, f"侧边张力: {result_report['tension_side_lbs']:.1f} lbs", ha='center', va='center', fontsize=8, color='black', weight='bold', zorder=5)
                        
                        ax_heat.set_xlim(-0.6, 0.6)
                        ax_heat.set_ylim(-0.6, 0.6)
                        ax_heat.set_aspect('equal')
                        ax_heat.axis('off')
                        ax_heat.set_title("线床各分区张力与健康度体检", pad=20)
                        st.pyplot(fig_heat)
                else:
                    st.pyplot(fig3)
                        
            else:
                st.warning("未能正确匹配到 f2 模态。请确保录音清晰无杂音。")
                
        with tab4:
            st.subheader("物理诊断与高阶模态偏差分析")
            report = result['physics_report']
            
            # Display resonance warnings
            if "resonance_warning" in report and report["resonance_warning"]:
                st.error(report["resonance_warning"])
                
            st.markdown("### 📊 振动品质因子 (Vibration Quality)")
            col_q, col_d = st.columns(2)
            with col_q:
                st.metric(label="振动品质因子 (Q-Factor)", value=f"{report['uniformity_score']:.0f} / 100")
                st.progress(int(report['uniformity_score']))
                st.caption(f"Q值: {report['q_factor']:.1f}  \u2014  Q 反映系统总阻尼，主要受线材内部摩擦、老化程度和拍框能量泄漏影响。新线 Q 高，老线 Q 低。与穿线均匀度关联较弱。")
                with st.expander("\U0001f50d Q-Factor 验证明细"):
                    width_hz = report.get('verification_data', {}).get('width_hz', 0.0)
                    st.code(f"主频(f1): {result['f1']:.1f} Hz\n半高全宽(FWHM): {width_hz:.2f} Hz\nQ值计算式: f1 / FWHM = {report['q_factor']:.1f}")
            with col_d:
                st.metric(label="线材老化与弹性诊断", value=report['elasticity'])
                st.caption(f"阻尼衰减常数: {report['decay_rate']:.1f} (越低代表线材弹性越好)")
                with st.expander("🔍 Decay Rate 验证明细"):
                    decays = report.get('verification_data', {}).get('all_decays', [])
                    decays_str = ", ".join([f"{d:.1f}" for d in decays])
                    st.code(f"各次敲击RMS阻尼常数: [{decays_str}]\n取中位数 (Median): {report['decay_rate']:.1f}")
                
            st.markdown("---")
            st.markdown("### ⚡ 瞬态时间与动态打感 (Dynamic Feel)")
            st.markdown("提取敲击瞬间极高精度的物理起振时间 (Attack Time)，量化线床驻留时间与打感硬度：")
            col_a, col_f = st.columns(2)
            with col_a:
                st.metric(label="物理起振时间 (Attack Time)", value=f"{report['attack_time_ms']:.2f} ms")
            with col_f:
                st.metric(label="击球硬度/持球感得分", value=f"{report['feel_score']:.0f} / 100", delta=report['feel_diagnosis'], delta_color="off")
                st.progress(int(report['feel_score']))
                
            st.markdown("---")
            st.markdown("### 🪢 主横线独立张力与网压解算")
            st.markdown("基于正交各向异性膜解析模型（Orthotropic Membrane），将综合磅数精确拆解为横竖线绝对张力与网压平衡度：")
            col_m, col_c, col_diff, col_pb = st.columns(4)
            with col_m:
                st.metric(label="竖线 (Main) 张力", value=f"{report.get('tension_main', result['tension_lbs']):.1f} lbs")
            with col_c:
                st.metric(label="横线 (Cross) 张力", value=f"{report.get('tension_cross', result['tension_lbs']):.1f} lbs")
            with col_diff:
                diff = abs(report.get('tension_main', 0) - report.get('tension_cross', 0))
                st.metric(label="横竖差磅", value=f"{diff:.1f} lbs")
            with col_pb:
                pb = report.get('pressure_balance', 1.0)
                if pb >= 1.0:
                    pb_text = "横向占优"
                else:
                    pb_text = "纵向占优"
                st.metric(label="网压平衡度 (T_cross / T_main)", value=f"{pb:.2f}", delta=pb_text, delta_color="off")
                
            with st.expander("🔍 张力解析方程验证明细"):
                r2_obs = report.get('verification_data', {}).get('r2_obs', None)
                if r2_obs is not None:
                    r2_theory = report.get('verification_data', {}).get('r2_theory', 1.590)
                    st.code(f"等磅基准基底 (r2_theory): {r2_theory:.3f}\n实测 f2/f1 频率比 (r2_obs): {r2_obs:.3f}\n归一化主横张力比 (T_c / T_m): {pb:.2f}\n注: 1.00 代表等张力平衡；比例高于 1.00 代表横线偏硬。")
                else:
                    st.code("未检测到有效二阶模态 (f2)，无法解耦横竖张力。")
                
            if result_report.get("is_multi_point", False):
                st.markdown("---")
                st.markdown("### 🩺 分区体检声学参数比对")
                
                col_names = ["中心 (Center)"]
                cols_data = [result]
                
                if result_report.get('top'):
                    col_names.append("拍头 (Top)")
                    cols_data.append(result_report['top'])
                if result_report.get('side'):
                    col_names.append("拍侧 (Side)")
                    cols_data.append(result_report['side'])
                    
                cols = st.columns(len(col_names))
                for idx_col, col in enumerate(cols):
                    with col:
                        st.markdown(f"#### **{col_names[idx_col]}**")
                        data = cols_data[idx_col]
                        f1_val = data['f1']
                        t_val = data['tension_lbs']
                        q_val = data['physics_report']['q_factor']
                        d_val = data['physics_report']['decay_rate']
                        
                        st.write(f"- **主频 f1**: {f1_val:.2f} Hz")
                        st.write(f"- **计算磅数**: {t_val:.1f} lbs")
                        st.write(f"- **品质因数 Q**: {q_val:.1f}")
                        st.write(f"- **衰减率**: {d_val:.1f} s⁻¹")
                        
                        peaks_str = ", ".join([f"{n.split()[0]}:{p_d['freq']:.0f}Hz" for n, p_d in data.get('matched_peaks', {}).items()])
                        st.write(f"- **激发的模态峰**: {peaks_str}")
            st.markdown("---")
            st.markdown("### 📈 模态偏移度 (拍框几何影响)")
            st.markdown(f"**高阶模态偏移:** {report['modal_deviation']}")
            st.markdown(f"**平均偏移率:** {report['inharmonicity_slope']*100:.2f}%")
            st.caption("偏移主要来源于拍框形状与圆膜理论的差异，而非线材刚度。")
            st.markdown(f"**形状/各向异性诊断 (f2 偏离):** {report.get('shape_diagnosis', '无法判断（f2 未检测到或已剔除）')}")
            
            # Plot scatter of ratio vs residuals
            fig4, ax4 = plt.subplots(figsize=(8, 4))
            
            ratios = []
            resids = []
            colors = []
            
            for name, data in result['matched_peaks'].items():
                if name == "f1 (0,1)":
                    continue
                r = data["ratio"]
                dev = report['residuals'].get(name, 0)
                w = report['weights'].get(name, 1.0)
                
                ratios.append(r)
                resids.append(dev * 100) # in percentage
                
                if w == 0:
                    c = 'red'
                elif r > 2.0:
                    c = 'purple'
                else:
                    c = 'blue'
                colors.append(c)
                
                ax4.text(r, dev*100 + 0.5, name.split()[0], ha='center', fontsize=9)
                
            ax4.scatter(ratios, resids, c=colors, s=50)
            ax4.axhline(0, color='black', linestyle='--', linewidth=1)
            ax4.set_xlabel("理论贝塞尔比值 (R_k)")
            ax4.set_ylabel("频移残差 Deviation (%)")
            ax4.set_title("高阶模态频移与非谐性分析")
            ax4.grid(True, alpha=0.3)
            
            if len(ratios) > 1:
                # Add trendline for high order modes
                high_r = [r for r in ratios if r > 2.0]
                high_res = [res for r, res in zip(ratios, resids) if r > 2.0]
                if len(high_r) >= 2:
                    z = np.polyfit(high_r, high_res, 1)
                    p = np.poly1d(z)
                    ax4.plot(high_r, p(high_r), "r--", alpha=0.5, label="非谐性趋势线")
                    ax4.legend()
                    
            st.pyplot(fig4)

        # 3. Peak Ratios
        st.subheader("模态峰比值 (无量纲指纹)")
        st.markdown("理论上，无量纲峰比只与拍框形状和边界有关，可用于校验线床均匀度与横纵差磅。")
        
        ratio_texts = []
        for name, p_data in result['matched_peaks'].items():
            p = p_data["freq"]
            if p != f1:
                ratio_texts.append(f"{name.split()[0]}: {p/f1:.3f}")
        
        if ratio_texts:
            st.code("实测峰比: " + " | ".join(ratio_texts))
        else:
            st.code("未提取到高阶模态峰比")

    # Temp file cleanup is handled inside process_audio_cached_v33 (finally block).
else:
    st.info("请在左侧侧边栏调整参数，或直接上传音频文件开始测试。")
    st.markdown("""
    ### 使用指南
    1. 使用手机自带录音机，将麦克风靠近拍面中心上方 20-30cm。
    2. 用废旧羽毛球的球头轻轻敲击拍面正中心 3-5 次。
    3. 将保存的录音文件上传至此处。
    4. 观察基频 $f_1$ 识别是否准确，以及得出的等效磅数。
    """)
