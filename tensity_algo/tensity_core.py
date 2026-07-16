import numpy as np
import math
import librosa
from scipy.signal import find_peaks, peak_widths

class TensityCore:
    def __init__(self):
        # Default string parameters (0.66mm nylon)
        self.mu = 3.763e-4  # kg/m (Default string parameters: 0.66mm nylon)
        self.L_eff = 0.242  # effective length in meters (calibrated for 2D formula)
        self.N = 22        # number of strings in one direction
        
    def analyze_audio(self, audio_path, shape_type="平头拍 (Isometric)"):
        """
        Analyze audio file to find the fundamental frequency and calculate tension.
        """
        # Load audio (mono, 48kHz target rate to prevent OS-level resampling drift)
        y, sr = librosa.load(audio_path, sr=48000, mono=True)
        
        # Use onset detection to find all hits in the audio
        onset_env = librosa.onset.onset_strength(y=y, sr=sr)
        # backtrack=True helps align the onset to the actual start of the transient
        onsets = librosa.onset.onset_detect(onset_envelope=onset_env, sr=sr, backtrack=True)
        
        if len(onsets) == 0:
            return None, "Error: 未能在音频中检测到清晰的敲击声。"
            
        onset_samples = librosa.frames_to_samples(onsets)
        
        valid_onsets = []
        min_distance    = int(0.5 * sr)   # minimum gap between valid hits: 500 ms
        window_size     = int(sr * 0.2)   # FFT analysis window: 200 ms
        decay_window_size = int(sr * 0.5) # decay analysis window: 500 ms

        # Pre-filtering: two gates applied in order
        #  (1) Spacing gate — skip onsets < 500 ms after the previous valid one.
        #      This prevents room echo / reverb from being counted as a second hit,
        #      which would lower the averaged spectral peak sharpness and corrupt Q.
        #  (2) Amplitude threshold gate — np.max(np.abs(segment)) > 0.01 rejects low-frequency
        #      ambient noise (traffic, footsteps, speech) and soft noise.
        for start in onset_samples:
            # Transient Peak Alignment: find the sample of maximum absolute amplitude in [start - 5ms, start + 15ms]
            search_back = int(sr * 0.005)
            search_forward = int(sr * 0.015)
            left_idx = max(0, start - search_back)
            right_idx = min(len(y), start + search_forward)
            if right_idx > left_idx:
                peak_offset = np.argmax(np.abs(y[left_idx:right_idx]))
                exact_start = left_idx + peak_offset
                aligned_start = max(0, exact_start - int(sr * 0.002)) # 2ms before peak to catch rise
            else:
                aligned_start = start

            if valid_onsets and (aligned_start - valid_onsets[-1]) < min_distance:
                continue   # too close to previous hit — likely echo, skip
            end = aligned_start + window_size
            if end > len(y): continue
            segment = y[aligned_start:end]
            if np.max(np.abs(segment)) > 0.01:
                valid_onsets.append(aligned_start)
                
        if not valid_onsets:
            # Re-align fallback if needed
            fallback_start = onset_samples[0] if len(onset_samples) > 0 else 0
            search_back = int(sr * 0.005)
            search_forward = int(sr * 0.015)
            left_idx = max(0, fallback_start - search_back)
            right_idx = min(len(y), fallback_start + search_forward)
            if right_idx > left_idx:
                peak_offset = np.argmax(np.abs(y[left_idx:right_idx]))
                exact_start = left_idx + peak_offset
                aligned_fallback = max(0, exact_start - int(sr * 0.002))
            else:
                aligned_fallback = fallback_start
            valid_onsets = [aligned_fallback]
            
        all_mags = []
        all_attacks = []
        all_decays = []
        first_y_hit = None
        
        for start_sample in valid_onsets:
            end_sample = start_sample + window_size
            if end_sample > len(y):
                y_hit = np.pad(y[start_sample:], (0, end_sample - len(y)))
            else:
                y_hit = y[start_sample:end_sample]
                
            if first_y_hit is None:
                first_y_hit = y_hit
                
            # Time-domain envelope for Attack Time
            samples_30ms = int(sr * 30 / 1000)
            raw_attack = y_hit[:samples_30ms] if len(y_hit) > samples_30ms else y_hit
            env = np.abs(raw_attack)
            smooth_samples = max(1, int(sr * 1.5 / 1000))
            smoothed_env = np.convolve(env, np.ones(smooth_samples)/smooth_samples, mode='valid')
            
            max_val = np.max(smoothed_env)
            attack_idx = np.argmax(smoothed_env)
            threshold = 0.1 * max_val
            start_idx = np.argmax(smoothed_env > threshold)
            
            if attack_idx > start_idx:
                attack_time_ms = (attack_idx - start_idx) / sr * 1000
            else:
                attack_time_ms = attack_idx / sr * 1000
            all_attacks.append(attack_time_ms)
            
            # Decay rate: use a SEPARATE 500 ms window, not the 100 ms FFT window.
            # The 100 ms window covers only the first 5-20% of the actual decay curve
            # (typical badminton racket RT60 is 0.5-2 s), making slope estimates
            # extremely noisy. A 500 ms window gives a reliable exponential fit.
            end_decay = start_sample + decay_window_size
            if end_decay > len(y):
                y_decay = np.pad(y[start_sample:], (0, end_decay - len(y)))
            else:
                y_decay = y[start_sample:end_decay]
            rms_decay = librosa.feature.rms(y=y_decay, frame_length=512, hop_length=128)[0]
            # Dynamic thresholding: fit only the active decay segment above 10% of peak amplitude (down to -20 dB)
            # to prevent background noise floor from flattening the fitted slope on soft taps.
            peak_idx = np.argmax(rms_decay)
            peak_val = rms_decay[peak_idx]
            threshold_val = 0.10 * peak_val
            
            start_idx_rms = peak_idx + 2
            below_thr_indices = np.where(rms_decay[start_idx_rms:] < threshold_val)[0]
            if len(below_thr_indices) > 0:
                end_idx_rms = start_idx_rms + below_thr_indices[0]
            else:
                end_idx_rms = len(rms_decay) - 3
                
            decay = 0.0
            # Ensure we have at least 5 frames (~13ms) for a stable regression line
            if end_idx_rms > start_idx_rms + 5:
                rms_segment = rms_decay[start_idx_rms:end_idx_rms]
                log_rms   = np.log(rms_segment + 1e-10)
                time_axis = np.arange(len(log_rms)) * (128 / sr)
                z = np.polyfit(time_axis, log_rms, 1)
                decay = -z[0]
            all_decays.append(decay)
                
            # Apply a Hanning window to reduce spectral leakage
            window = np.hanning(len(y_hit))
            y_windowed = y_hit * window
            fft_result = np.fft.rfft(y_windowed)
            all_mags.append(np.abs(fft_result))
            
        avg_mags = np.mean(all_mags, axis=0)
        final_attack = float(np.median(all_attacks)) if all_attacks else 0.0
        final_decay = float(np.median(all_decays)) if all_decays else 0.0
        
        freqs = np.fft.rfftfreq(window_size, 1/sr)
        mags = avg_mags
        
        min_freq_idx = np.searchsorted(freqs, 500)
        max_freq_idx = np.searchsorted(freqs, 3500)
        
        mags_subset = mags[min_freq_idx:max_freq_idx]
        mags_norm = mags_subset / np.max(mags_subset) if len(mags_subset) > 0 and np.max(mags_subset) > 0 else mags_subset
        
        min_distance = int(50 / (sr / len(y_hit)))
        peaks, _ = find_peaks(mags_norm, height=0.1, distance=min_distance)
        
        if len(peaks) == 0:
            return None, "Error: No clear frequency peaks detected."
            
        actual_peak_indices = peaks + min_freq_idx
        peak_mags = mags[actual_peak_indices]
        
        # f1 = highest-amplitude peak in the physical badminton fundamental range [700, 1300] Hz.
        # This prevents locking onto high-order modes (like f2 at 1500 Hz or f4 at 2200 Hz) or noise.
        fundamental_indices = [i for i, idx in enumerate(actual_peak_indices) if 700 <= freqs[idx] <= 1300]
        if fundamental_indices:
            best_f1_idx = max(fundamental_indices, key=lambda i: peak_mags[i])
            f1_idx = actual_peak_indices[best_f1_idx]
            f1 = freqs[f1_idx]
        else:
            # Fallback to the highest peak >= 700 Hz if no peak falls in the standard fundamental range
            valid_indices = [i for i, idx in enumerate(actual_peak_indices) if freqs[idx] >= 700]
            if valid_indices:
                best_valid = max(valid_indices, key=lambda i: peak_mags[i])
                f1_idx = actual_peak_indices[best_valid]
                f1 = freqs[f1_idx]
            else:
                f1_idx = actual_peak_indices[np.argmax(peak_mags)]
                f1 = freqs[f1_idx]

        # Sub-bin parabolic interpolation — refines f1 from ±5 Hz (one half-bin at
        # 10 Hz/bin resolution) to sub-Hz, which is critical for achieving sub-0.5 lb
        # tension accuracy (0.5 lb ≈ 3-10 Hz at typical string bed frequencies).
        bin_width = freqs[1] - freqs[0] if len(freqs) > 1 else float(sr) / window_size
        if 0 < f1_idx < len(mags) - 1:
            a     = float(mags[f1_idx - 1])
            b     = float(mags[f1_idx])
            c_val = float(mags[f1_idx + 1])
            denom = a - 2.0 * b + c_val
            if abs(denom) > 1e-10:
                delta = 0.5 * (a - c_val) / denom   # fractional bin offset
                f1 = float(freqs[f1_idx]) + delta * bin_width
                f1 = max(700.0, min(2500.0, f1))     # clamp to realistic range

        tension_lbs = self.calculate_tension(f1)
        
        # Authoritative r2_theory for equal-tension baseline (circular membrane theory ≈ 1.594).
        # Defined ONCE here and reused throughout — do NOT redefine below.
        # Isometric (平头拍) is closer to circular; oval (圆头拍) has a slightly higher ratio.
        if "平头拍" in shape_type:
            r2_theory = 1.590
        else:
            r2_theory = 1.620
            
        # Standard theoretical Bessel ratios (including antisymmetric modes f3, f5)
        bessel_ratios = {
            "f2 (1,1)": r2_theory,
            "f3 (2,1)": 2.136,
            "f4 (0,2)": 2.295,
            "f5 (3,1)": 2.653,
            "f6 (1,2)": 2.918
        }
        
        matched_peaks = {"f1 (0,1)": {"freq": float(f1), "mag": float(mags[f1_idx]), "ratio": 1.0}}
        
        # 1. Extract physical resonance peaks in the relevant frequency range.
        # Constrained to [f1*1.2, f1*3.5] to exclude:
        #   - Low-frequency noise (50/60 Hz mains hum, hand-held frame resonance)
        #   - Ultra-high frequency noise beyond any plausible string bed mode
        search_lo = np.searchsorted(freqs, f1 * 1.2)
        search_hi = np.searchsorted(freqs, f1 * 3.5)
        min_peak_h    = 0.05 * float(mags[f1_idx])          # >= 5% of f1 amplitude
        min_peak_dist = max(1, int(0.015 * f1 / bin_width))  # spacing gate
        peaks_in_range, _ = find_peaks(mags[search_lo:search_hi],
                                       height=min_peak_h,
                                       distance=min_peak_dist)
        all_peaks = peaks_in_range + search_lo   # convert back to global indices
        
        # 2. Assign each physical peak to its closest theoretical Bessel mode.
        # Uses frequency-percentage margin (±12% for f2, ±15% for f3-f6),
        # identical to the search-window visualization in app.py.
        mode_candidates = {name: [] for name in bessel_ratios}
        
        for pk in all_peaks:
            f_pk = float(freqs[pk])
            # skip peaks extremely close to f1 (within ±4%)
            if abs(f_pk - f1) < 0.04 * f1:
                continue
                
            r_pk = f_pk / f1
            
            # Find the theoretical mode with the minimum ratio deviation
            best_mode = None
            min_dev = float('inf')
            
            for name, ratio in bessel_ratios.items():
                dev = abs(r_pk - ratio)
                if dev < min_dev:
                    min_dev = dev
                    best_mode = name
                    
            if best_mode is not None:
                expected_ratio = bessel_ratios[best_mode]
                # ±12% for f2, ±15% for others (same as app.py shaded windows)
                pct_margin = 0.12 if best_mode == "f2 (1,1)" else 0.15
                max_dev = expected_ratio * pct_margin
                
                # Check if it fits within the search window
                if min_dev <= max_dev:
                    prox_weight = np.exp(-3.0 * (min_dev / max_dev) ** 2)
                    score = float(mags[pk]) * prox_weight
                    mode_candidates[best_mode].append({
                        "freq": f_pk,
                        "mag": float(mags[pk]),
                        "score": score,
                        "ratio": expected_ratio
                    })
                    
        # 3. For each mode, choose the candidate peak with the highest score
        # Modes that received no physical peaks (e.g. f3/f5) are automatically omitted.
        for name in bessel_ratios:
            candidates = mode_candidates[name]
            if candidates:
                best_cand = max(candidates, key=lambda x: x["score"])
                matched_peaks[name] = {
                    "freq": best_cand["freq"],
                    "mag": best_cand["mag"],
                    "ratio": best_cand["ratio"]
                }
                
        # Q-Factor calculation
        results_half = peak_widths(mags, [f1_idx], rel_height=0.5)
        width_bins = results_half[0][0]
        width_hz   = width_bins * (sr / window_size)
        q_factor   = f1 / width_hz if width_hz > 0 else 0
        
        physics_report = self.analyze_physics(matched_peaks, q_factor, final_decay, final_attack)
        joint_tension_lbs = self.calculate_joint_tension(matched_peaks, physics_report)
        # 2D Rayleigh-Ritz Elliptical Membrane tension split model (unified with Rust)
        t_main = float(joint_tension_lbs)
        t_cross = float(joint_tension_lbs)
        
        # H/W ratio: Isometric frames are closer to square; oval frames are more elongated.
        hw_ratio = 0.245 / 0.195 if "平头拍" in shape_type else 0.250 / 0.190
        b_coeff = hw_ratio * hw_ratio
        a_coeff = r2_theory * r2_theory - b_coeff
        pressure_balance = 1.0
        
        if "f2 (1,1)" in matched_peaks and (matched_peaks["f2 (1,1)"]["mag"] / (mags[f1_idx] + 1e-10)) > 0.08:
            f2_data = matched_peaks["f2 (1,1)"]
            r2_obs = f2_data["freq"] / f1
            ratio_obs_sq = r2_obs * r2_obs
            
            x = (ratio_obs_sq - a_coeff) / b_coeff
            x = np.clip(x, 0.65, 1.35)
            
            t_main = 2.0 * joint_tension_lbs / (1.0 + x)
            t_cross = x * t_main
            pressure_balance = x
        elif "f4 (0,2)" in matched_peaks:
            f4_data = matched_peaks["f4 (0,2)"]
            r4_obs = f4_data["freq"] / f1
            ratio_obs_sq = r4_obs * r4_obs
            b4_coeff = 2.0
            a4_coeff = 2.295 * 2.295 - b4_coeff
            
            x = (ratio_obs_sq - a4_coeff) / b4_coeff
            x = np.clip(x, 0.65, 1.35)
            
            t_main = 2.0 * joint_tension_lbs / (1.0 + x)
            t_cross = x * t_main
            pressure_balance = x
            
        physics_report["tension_main"] = t_main
        physics_report["tension_cross"] = t_cross
        physics_report["pressure_balance"] = pressure_balance
        physics_report["verification_data"] = {
            "width_hz": float(width_hz),
            "all_attacks": [float(x) for x in all_attacks],
            "all_decays": [float(x) for x in all_decays],
            "r2_obs": float(matched_peaks["f2 (1,1)"]["freq"] / f1) if "f2 (1,1)" in matched_peaks else None,
            "r2_theory": 1.590 if "平头拍" in shape_type else 1.620,
        }
        
        return {
            "f1": float(f1),
            "tension_lbs": float(tension_lbs),
            "joint_tension_lbs": float(joint_tension_lbs),
            "matched_peaks": matched_peaks,
            "physics_report": physics_report,
            "waveform": first_y_hit,
            "freqs": freqs,
            "mags": mags,
            "sr": sr,
            "hit_count": len(valid_onsets),
            "shape_type": shape_type
        }, None

    def calculate_tension(self, f1):
        """
        Calculate tension using the precise 2D formula.
        T = (N/(N-1)) * mu * (2 * L_eff * f1)^2
        """
        # Wave speed
        c = 2 * self.L_eff * f1
        
        # Tension in Newtons
        T_N = (self.N / (self.N - 1)) * self.mu * (c ** 2)
        
        # Convert to lbs
        T_raw = T_N / 4.448
        if T_raw > 0:
            # Reconstruct effective diameter in mm from line density (assuming standard nylon density of 1100 kg/m3)
            d_mm = 2000.0 * math.sqrt(self.mu / (1100.0 * math.pi))
            
            # Parametric boundary factor gamma based on effective length scale:
            gamma = 0.2338 * ((0.242 / self.L_eff) ** 2)
            
            # Parametric interlocking factor alpha based on bending stiffness and shear angle coupling:
            alpha = 0.03157 - 0.005 * (d_mm - 0.63)
            
            gamma_sq = gamma * gamma
            four_alpha = 4.0 * alpha
            two_alpha = 2.0 * alpha
            
            return (-gamma + math.sqrt(gamma_sq + four_alpha * T_raw)) / two_alpha
        return 0.0

    # NOTE: _hps_fundamental was removed in v12 refactoring.
    # Badminton racket modes are non-harmonic (~1:1.59:2.14), making HPS
    # fundamentally unsuitable. Max-peak + parabolic interpolation is used instead.

    def analyze_physics(self, matched_peaks, q_factor, decay_rate, attack_time_ms):
        report = {}
        f1 = matched_peaks["f1 (0,1)"]["freq"]
        
        residuals = {}
        weights = {}
        deviations = []
        
        for name, data in matched_peaks.items():
            if name == "f1 (0,1)":
                weights[name] = 1.0
                continue
                
            theo_freq = f1 * data["ratio"]
            actual_freq = data["freq"]
            rel_dev = (actual_freq - theo_freq) / theo_freq
            residuals[name] = rel_dev
            
            weight = 1.0
            
            # 1. Frame Resonance Anomaly Detection (Outlier rejection)
            if rel_dev < -0.10 or rel_dev > 0.12:
                report["resonance_warning"] = report.get("resonance_warning", "") + f" ⚠️ {name} 峰频移异常 (偏差 {rel_dev*100:.1f}%)，疑似遭遇拍框共振杂化，已剔除。"
                weight = 0.0
            else:
                deviations.append((data["ratio"], rel_dev))
                
            weights[name] = weight
            
        # 2. Modal Deviation Analysis
        # NOTE: Deviations of f3-f6 from Bessel ratios are primarily caused by
        # the frame geometry (non-circular shape, isometric flat-top), NOT by
        # string stiffness. True string-stiffness inharmonicity (Rayleigh correction)
        # is ~0.05-0.5% at these frequencies — two orders of magnitude smaller than
        # the observed 1-4% deviations. We report the deviation magnitude without
        # attributing it to string material.
        high_order_devs = [dev for r, dev in deviations if r > 2.0]
        if high_order_devs:
            avg_high_dev = np.mean(high_order_devs)
            report["inharmonicity_slope"] = avg_high_dev
            abs_avg = abs(avg_high_dev)
            if abs_avg > 0.03:
                report["modal_deviation"] = "偏移较大 (拍框形状与圆膜差异显著，或拍框共振干扰)"
            elif abs_avg > 0.01:
                report["modal_deviation"] = "中等偏移 (典型等距拍头形状影响)"
            else:
                report["modal_deviation"] = "偏移极小 (接近理想圆膜)"
        else:
            report["modal_deviation"] = "数据不足 (未检测到足够的高阶模态)"
            report["inharmonicity_slope"] = 0.0
            
        # 3. Shape & Anisotropy
        # f2_dev = (actual - theo) / theo
        # f2_dev < 0 → r2_obs < r2_theory → Cross tension dominates (横向占优) → 横向拉伸
        # f2_dev > 0 → r2_obs > r2_theory → Main tension dominates (纵向占优) → 纵向拉伸
        # Threshold aligned with tension split confidence gate (8% relative magnitude):
        # only diagnose direction if deviation exceeds measurement noise floor.
        if "f2 (1,1)" in residuals:
            f2_dev = residuals["f2 (1,1)"]
            if f2_dev < -0.005:
                report["shape_diagnosis"] = "横向拉伸 (横线张力偏低/竖线相对偏高)"
            elif f2_dev > 0.005:
                report["shape_diagnosis"] = "纵向拉伸 (横线张力偏高/竖线相对偏低)"
            else:
                report["shape_diagnosis"] = "接近理想平衡"
                
        # 4. Q-Factor (Uniformity Score)
        report["q_factor"] = q_factor
        q_score = np.clip((q_factor - 15) / (55 - 15) * 100, 0, 100)
        report["uniformity_score"] = q_score
        
        # 5. Decay Rate (Elasticity/Aging)
        report["decay_rate"] = decay_rate
        if decay_rate < 15:
            report["elasticity"] = "极佳 (新线或高弹线，内部摩擦小)"
        elif decay_rate < 30:
            report["elasticity"] = "良好 (处于正常使用寿命)"
        else:
            report["elasticity"] = "老化/发木 (内部阻尼大，建议换线)"
            
        # 6. Attack Time & Feel Score (Dwell Time Quantification)
        report["attack_time_ms"] = attack_time_ms
        # A soft tap with a cork takes longer than a full-speed smash. Typical tap dwell: 1.5 - 8.0 ms.
        feel_score = 100 * np.clip((8.0 - attack_time_ms) / (8.0 - 1.5), 0.0, 1.0)
        report["feel_score"] = feel_score
        if attack_time_ms > 12.0:
            report["feel_diagnosis"] = "数据异常 (检测到超长瞬态，疑似使用手指敲击)"
        elif feel_score >= 60:
            report["feel_diagnosis"] = "偏硬/清脆 (起振极快，适合发力扣杀与平抽)"
        else:
            report["feel_diagnosis"] = "偏软/持球 (驻留时间长，适合拉吊与网前控制)"
                
        report["residuals"] = residuals
        report["weights"] = weights
        return report

    def calculate_joint_tension(self, matched_peaks, physics_report):
        """
        Refine f1 by combining evidence from multiple structural modes.

        Design decisions
        ----------------
        - f2 EXCLUDED: f2 is anisotropy-sensitive and consumed by tension-split;
          including it here conflates two independent physical signals.
        - Normalized relative amplitude (mag / f1_mag): robust to recording gain,
          mic distance, and phone model — absolute magnitudes are meaningless.
        - Higher modes (f3+) carry an extra uncertainty factor (0.4×) because
          their predicted positions are only approximate for non-circular rackets.
        """
        weights = physics_report.get("weights", {})
        f1_mag  = matched_peaks["f1 (0,1)"]["mag"] + 1e-10   # guard div-by-zero

        sum_weighted_f1 = 0.0
        sum_weights     = 0.0

        for name, data in matched_peaks.items():
            w_phys = weights.get(name, 1.0)
            if w_phys == 0:
                continue

            # f2 is reserved exclusively for tension-split — skip here
            if name == "f2 (1,1)":
                continue

            # Normalized relative amplitude (gain-invariant)
            w_mag = data["mag"] / f1_mag

            # Penalty for higher modes whose positions are theoretically uncertain
            position_weight = 1.0 if name == "f1 (0,1)" else 0.4

            f1_est       = data["freq"] / data["ratio"]
            final_weight = w_mag * w_phys * position_weight
            sum_weighted_f1 += f1_est * final_weight
            sum_weights     += final_weight

        if sum_weights == 0:
            return self.calculate_tension(matched_peaks["f1 (0,1)"]["freq"])

        joint_f1 = sum_weighted_f1 / sum_weights
        return self.calculate_tension(joint_f1)

    def analyze_multi_point(self, audio_center_path, audio_top_path=None, audio_side_path=None, shape_type="平头拍 (Isometric)"):
        """
        Perform 3-point multi-point analysis to diagnostic local tension distribution.
        - Center: Core global tension baseline.
        - Top: Upper loop tension loss check (12 o'clock).
        - Side: Side frame anisotropy check (3/9 o'clock).
        
        Physics Principles (Bessel Mode Ratio Deviation Model):
        - We analyze local tap audio by finding the absolute highest spectrum peak in the [700, 3000] Hz range.
        - We compute the ratio of this local peak to the center global fundamental frequency f1: r_obs = f_local / f1_center.
        - We match r_obs to the nearest theoretical Bessel mode ratio (e.g. 1.000, 1.590, 2.136, 2.295, 2.653, 2.918).
        - Local health is determined by the relative deviation from the matched theoretical ratio.
          Tension is scaled proportionally.
        - This model uses pure frequency peaks, making it 100% invariant to tapping force, volume, and damping.
        """
        # 1. Base center analysis
        center_result, err = self.analyze_audio(audio_center_path, shape_type)
        if err:
            return None, f"中心音频分析错误: {err}"
            
        report = {
            "center": center_result,
            "top": None,
            "side": None,
            "is_multi_point": False,
            "top_health": 100.0,
            "side_health": 100.0,
            "tension_top_lbs": center_result["tension_lbs"],
            "tension_side_lbs": center_result["tension_lbs"]
        }
        
        f1_center = center_result["f1"]
        r2_theory = 1.590 if "平头拍" in shape_type else 1.620
        
        # Helper to classify tapping position based on relative energy of f1, f2, f4 modal bands in matched peaks
        def detect_tap_position(matched_peaks):
            if not matched_peaks or "f1 (0,1)" not in matched_peaks:
                return "unknown"
            
            f1_mag = matched_peaks["f1 (0,1)"]["mag"] + 1e-10
            f2_rel = matched_peaks["f2 (1,1)"]["mag"] / f1_mag if "f2 (1,1)" in matched_peaks else 0.0
            
            if f2_rel > 0.20:
                return "side"
            else:
                return "center"

        # 1.2 Validate Center Tapping Position
        pos_center = detect_tap_position(center_result["matched_peaks"])
        if pos_center == "side":
            report["center_warning"] = "⚠️ 检出上传错位：中心主音频被检测为【拍侧（3/9点）】敲击声，测得的基准磅数可能会严重偏高！请重新录制拍面中心位置。"

        # 2. Top-point Analysis (Directly run analyze_audio to get the local fundamental + overtones)
        if audio_top_path:
            top_result, err_top = self.analyze_audio(audio_top_path, shape_type)
            if not err_top and top_result is not None:
                report["is_multi_point"] = True
                report["top"] = top_result
                
                pos_top = detect_tap_position(top_result["matched_peaks"])
                if pos_top == "side":
                    report["top_health"] = 100.0
                    report["tension_top_lbs"] = center_result["tension_lbs"]
                    report["top_warning"] = "⚠️ 检出上传错位：拍头（12点）检测为【拍侧（3/9点）】敲击声，已自动校准为中心磅数，不作偏低误扣。"
                else:
                    # Bessel Mode Ratio Deviation Model for Top (using f4 mode deviation)
                    f4_data = top_result["matched_peaks"].get("f4 (0,2)")
                    if f4_data:
                        f4_obs = f4_data["freq"]
                        r4_obs = f4_obs / f1_center
                        r4_theory = 2.295
                        dev = (r4_obs - r4_theory) / r4_theory
                        # Tension is proportional to frequency squared (T ~ f^2), 
                        # so relative tension change is approx 2 * relative frequency change.
                        health = (1.0 + 2.0 * dev) * 100.0
                        report["top_health"] = float(np.clip(health, 50.0, 100.0))
                    else:
                        report["top_health"] = 100.0
                    
                    report["tension_top_lbs"] = center_result["tension_lbs"] * (report["top_health"] / 100.0)
            else:
                report["top_health"] = 100.0
                report["tension_top_lbs"] = center_result["tension_lbs"]
                if err_top:
                    report["top_warning"] = f"⚠️ 拍头（12点）：{err_top}"
                
        # 3. Side-point Analysis (Directly run analyze_audio to get the local fundamental + overtones)
        if audio_side_path:
            side_result, err_side = self.analyze_audio(audio_side_path, shape_type)
            if not err_side and side_result is not None:
                report["is_multi_point"] = True
                report["side"] = side_result
                
                pos_side = detect_tap_position(side_result["matched_peaks"])
                if pos_side != "side":
                    report["side_health"] = 100.0
                    report["tension_side_lbs"] = center_result["tension_lbs"]
                    report["side_warning"] = "⚠️ 检出上传错位：拍侧（3/9点）检测为【中心/拍头】敲击声，已自动对齐中心基准。"
                else:
                    # Bessel Mode Ratio Deviation Model for Side (using f2 mode deviation)
                    f2_data = side_result["matched_peaks"].get("f2 (1,1)")
                    if f2_data:
                        f2_obs = f2_data["freq"]
                        r2_obs = f2_obs / f1_center
                        dev = (r2_obs - r2_theory) / r2_theory
                        health = (1.0 + 2.0 * dev) * 100.0
                        report["side_health"] = float(np.clip(health, 50.0, 100.0))
                        
                        # Joint Multi-point Solver: Use the clean f2 from Side audio to update center split
                        hw_ratio = 0.245 / 0.195 if "平头拍" in shape_type else 0.250 / 0.190
                        b_coeff = hw_ratio * hw_ratio
                        a_coeff = r2_theory * r2_theory - b_coeff
                        ratio_obs_sq = r2_obs * r2_obs
                        
                        x = (ratio_obs_sq - a_coeff) / b_coeff
                        x = np.clip(x, 0.65, 1.35)
                        
                        joint_tension_lbs = center_result["joint_tension_lbs"]
                        t_main = 2.0 * joint_tension_lbs / (1.0 + x)
                        t_cross = x * t_main
                        
                        report["center"]["physics_report"]["tension_main"] = t_main
                        report["center"]["physics_report"]["tension_cross"] = t_cross
                        report["center"]["physics_report"]["pressure_balance"] = x
                        
                        # Update shape diagnosis!
                        if dev < -0.005:
                            report["center"]["physics_report"]["shape_diagnosis"] = "横向拉伸 (横线张力偏低/竖线相对偏高)"
                        elif dev > 0.005:
                            report["center"]["physics_report"]["shape_diagnosis"] = "纵向拉伸 (横线张力偏高/竖线相对偏低)"
                        else:
                            report["center"]["physics_report"]["shape_diagnosis"] = "接近理想平衡"
                    else:
                        report["side_health"] = 100.0
                        report["side_warning"] = "⚠️ 拍侧（3/9点）：已录音，但未检测到 f2 (1,1) 非对称频偏，无法解耦横竖线。请靠近拍框边缘轻敲。"
                    
                    report["tension_side_lbs"] = center_result["tension_lbs"] * (report["side_health"] / 100.0)
            else:
                report["side_health"] = 100.0
                report["tension_side_lbs"] = center_result["tension_lbs"]
                if err_side:
                    report["side_warning"] = f"⚠️ 拍侧（3/9点）：{err_side}"
                
        return report, None

if __name__ == "__main__":
    print("TensityCore initialized.")
