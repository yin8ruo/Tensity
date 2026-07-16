use std::f32::consts::PI;
use realfft::RealFftPlanner;

// ============================================================
// String Material Database (from paper: Sensors 2023, 23, 5957)
// ============================================================

#[derive(Clone, Debug)]
struct StringProfile {
    name: &'static str,
    material: &'static str,
    density_kg_m3: f32,
    diameter_mm: f32,
}

const STRING_DB: &[StringProfile] = &[
    // Yonex BG Series (Nylon / Multifilament)
    StringProfile { name: "BG65",    material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.70 },
    StringProfile { name: "BG65Ti",  material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.70 },
    StringProfile { name: "BG66",    material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.66 },
    StringProfile { name: "BG66UM",  material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.65 },
    StringProfile { name: "BG80",    material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.68 },
    StringProfile { name: "BG80P",   material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.68 },
    StringProfile { name: "BG85",    material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.67 },
    StringProfile { name: "BGAB",    material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.67 },
    StringProfile { name: "BG68Ti",  material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.68 },
    StringProfile { name: "NBG95",   material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.69 },
    StringProfile { name: "NBG98",   material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.66 },
    StringProfile { name: "NBG99",   material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.69 },
    StringProfile { name: "EXBOLT63", material: "Nylon",    density_kg_m3: 1100.0, diameter_mm: 0.63 },
    StringProfile { name: "EXBOLT65", material: "Nylon",    density_kg_m3: 1100.0, diameter_mm: 0.65 },
    StringProfile { name: "EXBOLT68", material: "Nylon",    density_kg_m3: 1100.0, diameter_mm: 0.68 },
    // Yonex Polyester
    StringProfile { name: "POLYTOUR PRO", material: "Polyester", density_kg_m3: 1380.0, diameter_mm: 0.69 },
    // Li-Ning Series (Nylon)
    StringProfile { name: "LN-No.1", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.65 },
    StringProfile { name: "LN-No.5", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.69 },
    StringProfile { name: "LN-No.7", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.70 },
    // Victor Series (Nylon)
    StringProfile { name: "VBS-63",  material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.63 },
    StringProfile { name: "VBS-66N", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.66 },
    StringProfile { name: "VBS-68P", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.68 },
    StringProfile { name: "VBS-70",  material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.70 },
    // Natural Gut
    StringProfile { name: "NaturalGut", material: "NaturalGut", density_kg_m3: 1320.0, diameter_mm: 0.70 },
    // Kevlar
    StringProfile { name: "Kevlar",  material: "Kevlar",    density_kg_m3: 1440.0, diameter_mm: 0.70 },
    // Generic Series (Nylon)
    StringProfile { name: "通用63尼龙线", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.63 },
    StringProfile { name: "通用67尼龙线", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.67 },
    StringProfile { name: "通用70尼龙线", material: "Nylon",     density_kg_m3: 1100.0, diameter_mm: 0.70 },
];

const DEFAULT_MU: f32 = 3.763e-4; // 0.66mm Nylon fallback

fn get_mu_for_string(model: &str) -> f32 {
    if model.is_empty() || model == "默认" || model == "默认 (0.66mm尼龙线)" {
        return DEFAULT_MU;
    }
    for profile in STRING_DB {
        if model.eq_ignore_ascii_case(profile.name) {
            let r_m = profile.diameter_mm / 2.0 / 1000.0;
            return profile.density_kg_m3 * PI * r_m * r_m;
        }
    }
    DEFAULT_MU
}

fn parse_string_model(model: &str) -> (f32, f32, f32) {
    let mu;
    let mut l_eff = 0.242;
    let mut strings_n = 22.0;

    if model.starts_with("CUSTOM:") {
        // Format: "CUSTOM:dia=0.65,den=1100.0,len=0.242,num=22.0"
        let params_str = &model[7..];
        let mut diameter = 0.67; // fallback diameter
        let mut density = 1100.0; // fallback density

        for part in params_str.split(',') {
            let kv: Vec<&str> = part.split('=').collect();
            if kv.len() == 2 {
                let key = kv[0].trim();
                let val = kv[1].trim();
                if let Ok(num) = val.parse::<f32>() {
                    match key {
                        "dia" => diameter = num,
                        "den" => density = num,
                        "len" => l_eff = num,
                        "num" => strings_n = num,
                        _ => {}
                    }
                }
            }
        }
        let r_m = diameter / 2.0 / 1000.0;
        mu = density * PI * r_m * r_m;
    } else {
        mu = get_mu_for_string(model);
    }

    (mu, l_eff, strings_n)
}


/// List all available string models for UI dropdown
pub fn list_string_models() -> Vec<String> {
    STRING_DB.iter().map(|p| p.name.to_string()).collect()
}

// ============================================================
// Data Structures
// ============================================================

#[derive(serde::Serialize, Clone, Debug)]
pub struct MatchedPeak {
    pub name: String,
    pub freq: f32,
    pub mag: f32,
    pub ratio: f32,
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct PhysicsReport {
    pub tension_main: f32,
    pub tension_cross: f32,
    pub pressure_balance: f32,
    pub inharmonicity_slope: f32,
    pub modal_deviation: String,
    pub shape_diagnosis: String,
    pub q_factor: f32,
    pub uniformity_score: f32,
    pub decay_rate: f32,
    pub elasticity: String,
    pub attack_time_ms: f32,
    pub feel_score: f32,
    pub feel_diagnosis: String,
    pub resonance_warning: String,
    pub r2_obs: Option<f32>,
    pub r2_theory: f32,
    pub power_kjs: f32,
    pub rebound_speed_ms: f32,
    pub power_control_balance: String,
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct AudioResult {
    pub f1: f32,
    pub tension_lbs: f32,
    pub joint_tension_lbs: f32,
    pub matched_peaks: Vec<MatchedPeak>,
    pub physics_report: PhysicsReport,
    pub waveform: Vec<f32>,
    pub freqs: Vec<f32>,
    pub mags: Vec<f32>,
    pub tap_mags: Vec<Vec<f32>>,
    pub sr: i32,
    pub hit_count: i32,
    pub shape_type: String,
    pub string_model: String,
}

#[derive(serde::Serialize, Clone, Debug)]
pub struct MultiPointResult {
    pub center: AudioResult,
    pub top: Option<AudioResult>,
    pub side: Option<AudioResult>,
    pub is_multi_point: bool,
    pub top_health: f32,
    pub side_health: f32,
    pub tension_top_lbs: f32,
    pub tension_side_lbs: f32,
    pub center_warning: String,
    pub top_warning: String,
    pub side_warning: String,
}

// Core Physics Functions
// ============================================================

fn calculate_lbs(f1: f32, mu: f32, l_eff: f32, strings_n: f32) -> f32 {
    let c = 2.0 * l_eff * f1;
    let t_n = (strings_n / (strings_n - 1.0)) * mu * c.powi(2);
    let raw_lbs = t_n / 4.448;
    if raw_lbs > 0.0 {
        // Reconstruct effective diameter in mm from line density (assuming standard nylon density of 1100 kg/m3)
        let d_mm = 2000.0 * (mu / (1100.0 * std::f32::consts::PI)).sqrt();
        
        // Parametric boundary factor gamma based on effective length scale:
        let gamma = 0.2338 * (0.242 / l_eff).powi(2);
        
        // Parametric interlocking factor alpha based on bending stiffness and shear angle coupling:
        let alpha = 0.03157 - 0.005 * (d_mm - 0.63);
        
        let gamma_sq = gamma * gamma;
        let four_alpha = 4.0 * alpha;
        let two_alpha = 2.0 * alpha;
        
        (-gamma + (gamma_sq + four_alpha * raw_lbs).sqrt()) / two_alpha
    } else {
        0.0
    }
}

// Power-control estimation from paper Table 3 (Sensors 2023, 23, 5957)
// Interpolates between experimental data points: tension(lb) -> speed(m/s), power(kJ/s)
fn estimate_power_control(tension_lbs: f32) -> (f32, f32, String) {
    // Data from paper Table 3
    let data: [(f32, f32, f32); 6] = [
        (20.0, 91.4, 8.14),
        (22.0, 87.1, 8.52),
        (24.0, 86.0, 9.19),
        (28.0, 84.1, 10.47),
        (30.0, 82.5, 11.02),
        (34.0, 79.2, 11.95),
    ];

    let t = tension_lbs.clamp(20.0, 34.0);

    // Find bracketing interval
    let mut speed = data[0].1;
    let mut power = data[0].2;
    for i in 0..data.len() - 1 {
        if t >= data[i].0 && t <= data[i + 1].0 {
            let frac = (t - data[i].0) / (data[i + 1].0 - data[i].0);
            speed = data[i].1 + frac * (data[i + 1].1 - data[i].1);
            power = data[i].2 + frac * (data[i + 1].2 - data[i].2);
            break;
        }
        if i == data.len() - 2 {
            speed = data[data.len() - 1].1;
            power = data[data.len() - 1].2;
        }
    }

    let balance = if tension_lbs < 22.0 {
        "偏功率型 (低张力，高弹性回弹，球速快但控制弱)".to_string()
    } else if tension_lbs <= 26.0 {
        "均衡型 (攻守兼备，适合大多数水平)".to_string()
    } else if tension_lbs <= 30.0 {
        "偏控制型 (高张力，精准落点，适合网前细腻控制)".to_string()
    } else {
        "极端控制型 (超高张力，极低弹性，仅适合专业选手)".to_string()
    };

    (speed, power, balance)
}

// Detect hits in the raw audio buffer using a time-domain absolute envelope
fn detect_onsets(y: &[f32], sr: usize) -> Vec<usize> {
    let mut onsets = Vec::new();
    let min_dist = (0.5 * sr as f32) as usize; // 500 ms
    let threshold = 0.015;
    let search_back = (0.005 * sr as f32) as usize; // 5 ms
    let search_forward = (0.015 * sr as f32) as usize; // 15 ms
    let pre_peak = (0.002 * sr as f32) as usize; // 2 ms
    
    let mut i = 0;
    while i < y.len() {
        if y[i].abs() > threshold {
            let left = if i > search_back { i - search_back } else { 0 };
            let right = std::cmp::min(y.len(), i + search_forward);
            
            let mut peak_idx = left;
            let mut max_val = 0.0;
            for j in left..right {
                let abs_val = y[j].abs();
                if abs_val > max_val {
                    max_val = abs_val;
                    peak_idx = j;
                }
            }
            
            let aligned_start = if peak_idx > pre_peak { peak_idx - pre_peak } else { 0 };
            
            if onsets.is_empty() || (aligned_start - onsets.last().unwrap()) >= min_dist {
                if aligned_start + (0.1 * sr as f32) as usize <= y.len() {
                    onsets.push(aligned_start);
                    i = aligned_start + min_dist;
                    continue;
                }
            }
        }
        i += 1;
    }
    
    if onsets.is_empty() && !y.is_empty() {
        let mut max_idx = 0;
        let mut max_val = 0.0;
        for (idx, &val) in y.iter().enumerate() {
            if val.abs() > max_val {
                max_val = val.abs();
                max_idx = idx;
            }
        }
        let aligned_start = if max_idx > pre_peak { max_idx - pre_peak } else { 0 };
        if aligned_start + (0.1 * sr as f32) as usize <= y.len() {
            onsets.push(aligned_start);
        }
    }
    onsets
}

// Classify tap location (Center, Top, Side) by relative modal energy
fn detect_tap_position(matched_peaks: &[MatchedPeak]) -> String {
    let f1_data = matched_peaks.iter().find(|p| p.name == "f1 (0,1)");
    if f1_data.is_none() {
        return "unknown".to_string();
    }
    let f1_mag = f1_data.unwrap().mag + 1e-10;
    
    let f2_data = matched_peaks.iter().find(|p| p.name == "f2 (1,1)");
    let f2_rel = f2_data.map(|p| p.mag / f1_mag).unwrap_or(0.0);
    
    if f2_rel > 0.20 {
        "side".to_string()
    } else {
        "center".to_string()
    }
}

fn analyze_audio_impl(
    y: &[f32],
    sr: usize,
    shape_type: &str,
    mu: f32,
    l_eff: f32,
    strings_n: f32,
) -> Result<AudioResult, String> {
    let valid_onsets = detect_onsets(y, sr);
    if valid_onsets.is_empty() {
        return Err("Error: 未能在音频中检测到清晰的敲击声。".to_string());
    }
    
    let window_size = (sr as f32 * 0.2) as usize; // 200 ms
    let decay_window_size = (sr as f32 * 0.5) as usize; // 500 ms
    
    let mut all_mags = Vec::new();
    let mut all_attacks = Vec::new();
    let mut all_decays = Vec::new();
    let mut first_y_hit = Vec::new();
    
    let mut planner = RealFftPlanner::<f32>::new();
    let fft = planner.plan_fft_forward(window_size);
    
    for &start in &valid_onsets {
        let mut y_hit = vec![0.0f32; window_size];
        let end = start + window_size;
        if end > y.len() {
            let available = y.len() - start;
            y_hit[..available].copy_from_slice(&y[start..y.len()]);
        } else {
            y_hit.copy_from_slice(&y[start..end]);
        }
        
        if first_y_hit.is_empty() {
            first_y_hit = y_hit.clone();
        }
        
        // Attack time (30ms window)
        let samples_30ms = (sr as f32 * 0.03) as usize;
        let attack_len = std::cmp::min(y_hit.len(), samples_30ms);
        let mut env = vec![0.0f32; attack_len];
        for i in 0..attack_len {
            env[i] = y_hit[i].abs();
        }
        let smooth_samples = std::cmp::max(1, (sr as f32 * 0.0015) as usize); // 1.5ms
        let mut smoothed_env = Vec::new();
        if env.len() >= smooth_samples {
            for i in 0..=(env.len() - smooth_samples) {
                let sum: f32 = env[i..i + smooth_samples].iter().sum();
                smoothed_env.push(sum / smooth_samples as f32);
            }
        } else {
            smoothed_env = env.clone();
        }
        
        let mut max_val = 0.0f32;
        let mut attack_idx = 0;
        for (idx, &val) in smoothed_env.iter().enumerate() {
            if val > max_val {
                max_val = val;
                attack_idx = idx;
            }
        }
        
        let threshold = 0.1 * max_val;
        let mut start_idx = 0;
        for (idx, &val) in smoothed_env.iter().enumerate() {
            if val > threshold {
                start_idx = idx;
                break;
            }
        }
        
        let attack_time_ms = if attack_idx > start_idx {
            (attack_idx - start_idx) as f32 / sr as f32 * 1000.0
        } else {
            attack_idx as f32 / sr as f32 * 1000.0
        };
        all_attacks.push(attack_time_ms);
        
        // Decay rate (500ms window, RMS sliding window)
        let mut y_decay = vec![0.0f32; decay_window_size];
        let end_decay = start + decay_window_size;
        if end_decay > y.len() {
            let available = y.len() - start;
            y_decay[..available].copy_from_slice(&y[start..y.len()]);
        } else {
            y_decay.copy_from_slice(&y[start..end_decay]);
        }
        
        let frame_len = 512;
        let hop_len = 128;
        let mut rms_decay = Vec::new();
        let mut offset = 0;
        while offset + frame_len <= y_decay.len() {
            let frame = &y_decay[offset..offset + frame_len];
            let sum_sq: f32 = frame.iter().map(|&x| x * x).sum();
            let rms = (sum_sq / frame_len as f32).sqrt();
            rms_decay.push(rms);
            offset += hop_len;
        }
        
        let mut peak_val = 0.0f32;
        let mut peak_idx = 0;
        for (idx, &val) in rms_decay.iter().enumerate() {
            if val > peak_val {
                peak_val = val;
                peak_idx = idx;
            }
        }
        
        let threshold_val = 0.10 * peak_val;
        let start_idx_rms = peak_idx + 2;
        let mut end_idx_rms = rms_decay.len().saturating_sub(3);
        for idx in start_idx_rms..rms_decay.len() {
            if rms_decay[idx] < threshold_val {
                end_idx_rms = idx;
                break;
            }
        }
        
        let mut decay = 0.0f32;
        if end_idx_rms > start_idx_rms + 5 {
            let log_rms: Vec<f32> = rms_decay[start_idx_rms..end_idx_rms]
                .iter()
                .map(|&val| (val + 1e-10).ln())
                .collect();
            let time_axis: Vec<f32> = (0..log_rms.len())
                .map(|i| i as f32 * (hop_len as f32 / sr as f32))
                .collect();
            
            // Linear regression: y = a * x + b
            let n = log_rms.len() as f32;
            let sum_x: f32 = time_axis.iter().sum();
            let sum_y: f32 = log_rms.iter().sum();
            let sum_xx: f32 = time_axis.iter().map(|&x| x * x).sum();
            let sum_xy: f32 = time_axis.iter().zip(log_rms.iter()).map(|(&x, &y)| x * y).sum();
            
            let denom = n * sum_xx - sum_x * sum_x;
            if denom.abs() > 1e-10 {
                let a = (n * sum_xy - sum_x * sum_y) / denom;
                decay = -a;
            }
        }
        all_decays.push(decay);
        
        // FFT with Hann window
        let mut windowed = y_hit.clone();
        for i in 0..window_size {
            let w = 0.5 * (1.0 - (2.0 * PI * i as f32 / (window_size - 1) as f32).cos());
            windowed[i] *= w;
        }
        
        let mut outdata = fft.make_output_vec();
        if fft.process(&mut windowed, &mut outdata).is_ok() {
            let mags: Vec<f32> = outdata.iter().map(|c| (c.re * c.re + c.im * c.im).sqrt()).collect();
            all_mags.push(mags);
        }
    }
    
    if all_mags.is_empty() {
        return Err("Error: FFT processing failed.".to_string());
    }
    
    // Average magnitude spectrum
    let num_bins = all_mags[0].len();
    let mut avg_mags = vec![0.0f32; num_bins];
    for bin in 0..num_bins {
        let sum: f32 = all_mags.iter().map(|m| m[bin]).sum();
        avg_mags[bin] = sum / all_mags.len() as f32;
    }
    
    // Sort medians safely (handling NaNs by ordering them equal, preventing panics)
    all_attacks.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    all_decays.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    
    // Correct median computation for even/odd lengths
    let len_attacks = all_attacks.len();
    let final_attack = if len_attacks % 2 == 0 {
        (all_attacks[len_attacks / 2 - 1] + all_attacks[len_attacks / 2]) / 2.0
    } else {
        all_attacks[len_attacks / 2]
    };
    
    let len_decays = all_decays.len();
    let final_decay = if len_decays % 2 == 0 {
        (all_decays[len_decays / 2 - 1] + all_decays[len_decays / 2]) / 2.0
    } else {
        all_decays[len_decays / 2]
    };
    
    let bin_width = sr as f32 / window_size as f32;
    let freqs: Vec<f32> = (0..num_bins).map(|i| i as f32 * bin_width).collect();
    
    // Bins subset for [500, 3500] Hz
    let min_freq_idx = freqs.iter().position(|&f| f >= 500.0).unwrap_or(0);
    let max_freq_idx = freqs.iter().position(|&f| f >= 3500.0).unwrap_or(num_bins);
    
    let mags_subset = &avg_mags[min_freq_idx..max_freq_idx];
    let mut max_sub_mag = 0.0f32;
    for &val in mags_subset {
        if val > max_sub_mag { max_sub_mag = val; }
    }
    
    let mut mags_norm = vec![0.0f32; mags_subset.len()];
    if max_sub_mag > 0.0 {
        for i in 0..mags_subset.len() {
            mags_norm[i] = mags_subset[i] / max_sub_mag;
        }
    }
    
    // Custom Peak Finding: local maxima in 5-bin neighborhood
    let min_peak_distance = 5;
    let mut peaks = Vec::new();
    for i in 0..mags_norm.len() {
        let val = mags_norm[i];
        if val < 0.1 { continue; }
        
        let mut is_peak = true;
        let left_bound = i.saturating_sub(min_peak_distance);
        let right_bound = std::cmp::min(mags_norm.len(), i + min_peak_distance + 1);
        for j in left_bound..right_bound {
            if i != j && mags_norm[j] > val {
                is_peak = false;
                break;
            }
        }
        if is_peak {
            peaks.push(i);
        }
    }
    
    if peaks.is_empty() {
        return Err("Error: No clear frequency peaks detected.".to_string());
    }
    
    let actual_peak_indices: Vec<usize> = peaks.iter().map(|&idx| idx + min_freq_idx).collect();
    
    // Find fundamental f1 in [700, 1300] Hz
    let mut f1_idx = actual_peak_indices[0];
    let mut best_f1_mag = 0.0f32;
    let mut found_fundamental = false;
    for &idx in &actual_peak_indices {
        let f = freqs[idx];
        if f >= 700.0 && f <= 1300.0 {
            found_fundamental = true;
            if avg_mags[idx] > best_f1_mag {
                best_f1_mag = avg_mags[idx];
                f1_idx = idx;
            }
        }
    }
    
    if !found_fundamental {
        // Fallback to highest peak >= 700 Hz
        let mut best_fallback_mag = 0.0f32;
        let mut found_fallback = false;
        for &idx in &actual_peak_indices {
            if freqs[idx] >= 700.0 {
                found_fallback = true;
                if avg_mags[idx] > best_fallback_mag {
                    best_fallback_mag = avg_mags[idx];
                    f1_idx = idx;
                }
            }
        }
        if !found_fallback {
            // Ultimate fallback to highest peak overall
            let mut max_p_mag = 0.0f32;
            for &idx in &actual_peak_indices {
                if avg_mags[idx] > max_p_mag {
                    max_p_mag = avg_mags[idx];
                    f1_idx = idx;
                }
            }
        }
    }
    
    // Parabolic interpolation
    let mut f1 = freqs[f1_idx];
    if f1_idx > 0 && f1_idx < num_bins - 1 {
        let a = avg_mags[f1_idx - 1];
        let b = avg_mags[f1_idx];
        let c = avg_mags[f1_idx + 1];
        let denom = a - 2.0 * b + c;
        if denom.abs() > 1e-10 {
            let delta = 0.5 * (a - c) / denom;
            f1 = freqs[f1_idx] + delta * bin_width;
            f1 = f1.clamp(700.0, 2500.0);
        }
    }
    
    let tension_lbs = calculate_lbs(f1, mu, l_eff, strings_n);
    
    let r2_theory = if shape_type.contains("平头拍") { 1.590 } else { 1.620 };
    let bessel_ratios = vec![
        ("f2 (1,1)", r2_theory),
        ("f3 (2,1)", 2.136),
        ("f4 (0,2)", 2.295),
        ("f5 (3,1)", 2.653),
        ("f6 (1,2)", 2.918),
    ];
    
    let mut matched_peaks = vec![MatchedPeak {
        name: "f1 (0,1)".to_string(),
        freq: f1,
        mag: avg_mags[f1_idx],
        ratio: 1.0,
    }];
    
    // Match higher order modes
    let search_lo = freqs.iter().position(|&f| f >= f1 * 1.2).unwrap_or(0);
    let search_hi = freqs.iter().position(|&f| f >= f1 * 3.5).unwrap_or(num_bins);
    
    let min_peak_h = 0.05 * avg_mags[f1_idx];
    let min_peak_dist = 1.max((0.015 * f1 / bin_width) as usize);
    
    // Find peaks in [search_lo, search_hi]
    let mags_search = &avg_mags[search_lo..search_hi];
    let mut peaks_high = Vec::new();
    for i in 0..mags_search.len() {
        let val = mags_search[i];
        if val < min_peak_h { continue; }
        let mut is_peak = true;
        let left = i.saturating_sub(min_peak_dist);
        let right = std::cmp::min(mags_search.len(), i + min_peak_dist + 1);
        for j in left..right {
            if i != j && mags_search[j] > val {
                is_peak = false;
                break;
            }
        }
        if is_peak {
            peaks_high.push(i + search_lo);
        }
    }
    
    // Selection candidate helper struct to avoid reusing mag field
    #[derive(Clone)]
    struct SelectionCandidate {
        peak: MatchedPeak,
        score: f32,
    }

    // Candidate container
    let mut mode_candidates: Vec<Vec<SelectionCandidate>> = vec![Vec::new(); bessel_ratios.len()];
    for &pk in &peaks_high {
        let f_pk = freqs[pk];
        if (f_pk - f1).abs() < 0.04 * f1 { continue; }
        
        let r_pk = f_pk / f1;
        let mut best_mode_idx = 0;
        let mut min_dev = f32::INFINITY;
        for (m_idx, &(_, ratio)) in bessel_ratios.iter().enumerate() {
            let dev = (r_pk - ratio).abs();
            if dev < min_dev {
                min_dev = dev;
                best_mode_idx = m_idx;
            }
        }
        
        let (mode_name, expected_ratio) = bessel_ratios[best_mode_idx];
        let pct_margin = if mode_name == "f2 (1,1)" { 0.12 } else { 0.15 };
        let max_dev = expected_ratio * pct_margin;
        
        if min_dev <= max_dev {
            let prox_weight = (-3.0 * (min_dev / max_dev).powi(2)).exp();
            let score = avg_mags[pk] * prox_weight;
            mode_candidates[best_mode_idx].push(SelectionCandidate {
                peak: MatchedPeak {
                    name: mode_name.to_string(),
                    freq: f_pk,
                    mag: avg_mags[pk], // Keep original magnitude
                    ratio: expected_ratio,
                },
                score,
            });
        }
    }
    
    for candidates in mode_candidates.iter() {
        if !candidates.is_empty() {
            let mut best_cand = candidates[0].peak.clone();
            let mut max_score = -1.0f32;
            for cand in candidates {
                if cand.score > max_score {
                    max_score = cand.score;
                    best_cand = cand.peak.clone();
                }
            }
            matched_peaks.push(best_cand);
        }
    }
    
    // Q-factor: half-width of fundamental peak
    // Walk down left and right from peak to find index where magnitude drops to 0.5 * peak
    let target_mag = 0.5 * avg_mags[f1_idx];
    let mut left_idx = f1_idx;
    while left_idx > 0 && avg_mags[left_idx] > target_mag {
        left_idx -= 1;
    }
    let mut right_idx = f1_idx;
    while right_idx < num_bins - 1 && avg_mags[right_idx] > target_mag {
        right_idx += 1;
    }
    // Interpolate exact bounds
    let left_bound = if left_idx < f1_idx {
        left_idx as f32 + (target_mag - avg_mags[left_idx]) / (avg_mags[left_idx + 1] - avg_mags[left_idx] + 1e-10)
    } else {
        left_idx as f32
    };
    let right_bound = if right_idx > f1_idx {
        right_idx as f32 - (avg_mags[right_idx] - target_mag) / (avg_mags[right_idx] - avg_mags[right_idx - 1] + 1e-10)
    } else {
        right_idx as f32
    };
    
    let width_bins = right_bound - left_bound;
    let width_hz = width_bins * bin_width;
    let q_factor = if width_hz > 0.0 { f1 / width_hz } else { 0.0 };
    
    // Physics report
    let mut report = analyze_physics_report(&matched_peaks, q_factor, final_decay, final_attack);
    let joint_tension = calculate_joint_tension_impl(&matched_peaks, mu, l_eff, strings_n);
    
    // Anisotropy / Shape split (2D Rayleigh-Ritz Elliptical Membrane model)
    // f2/f1 ratios are split due to structural geometry (aspect ratio H/W) and tension difference.
    // Let x = T_cross / T_main.
    // We model: (f2 / f1)^2 = A + B * x
    // When T_cross = T_main (x = 1), (f2/f1)^2 = A + B = r2_theory^2.
    // We define: B = (H_eff / W_eff)^2. For badminton racket, H_eff/W_eff is typically ~24.5/19.5 ≈ 1.256.
    // So B ≈ 1.256^2 ≈ 1.58.
    // Thus A = r2_theory^2 - B.
    let is_flat_head = shape_type.contains("平头拍");
    let h_eff = if is_flat_head { 0.245 } else { 0.250 };
    let w_eff = if is_flat_head { 0.195 } else { 0.190 };
    let hw_ratio = h_eff / w_eff; // aspect ratio
    let b_coeff = hw_ratio * hw_ratio; // B = (H/W)^2
    let a_coeff = r2_theory * r2_theory - b_coeff;
    
    let mut t_main = joint_tension;
    let mut t_cross = joint_tension;
    let mut pressure_balance = 1.0;
    
    let mut r2_obs = None;
    if let Some(f2_data) = matched_peaks.iter().find(|p| p.name == "f2 (1,1)") {
        let ratio_obs = f2_data.freq / f1;
        r2_obs = Some(ratio_obs);
        let ratio_obs_sq = ratio_obs * ratio_obs;
        
        // Solve for x = T_cross / T_main: ratio_obs_sq = A + B * x => x = (ratio_obs_sq - A) / B
        let mut x = (ratio_obs_sq - a_coeff) / b_coeff;
        x = x.clamp(0.65, 1.35);
        
        t_main = 2.0 * joint_tension / (1.0 + x);
        t_cross = x * t_main;
        pressure_balance = x;
    } else if let Some(f4_data) = matched_peaks.iter().find(|p| p.name == "f4 (0,2)") {
        // Fallback: solve using f4 (0,2) symmetric mode
        // f4 ratio theoretical is 2.295. Let B4 = 2.0, A4 = 2.295^2 - 2.0 = 3.267
        let b4_coeff = 2.0;
        let a4_coeff = 2.295 * 2.295 - b4_coeff;
        
        let ratio_obs = f4_data.freq / f1;
        let ratio_obs_sq = ratio_obs * ratio_obs;
        
        let mut x = (ratio_obs_sq - a4_coeff) / b4_coeff;
        x = x.clamp(0.65, 1.35);
        
        t_main = 2.0 * joint_tension / (1.0 + x);
        t_cross = x * t_main;
        pressure_balance = x;
    }
    
    report.tension_main = t_main;
    report.tension_cross = t_cross;
    report.pressure_balance = pressure_balance;
    report.r2_obs = r2_obs;
    report.r2_theory = r2_theory;
    
    // Power-control estimation
    let (rebound_speed, power_kjs, pc_balance) = estimate_power_control(joint_tension);
    report.power_kjs = power_kjs;
    report.rebound_speed_ms = rebound_speed;
    report.power_control_balance = pc_balance;

    Ok(AudioResult {
        f1,
        tension_lbs,
        joint_tension_lbs: joint_tension,
        matched_peaks,
        physics_report: report,
        waveform: first_y_hit,
        freqs,
        mags: avg_mags,
        tap_mags: all_mags.iter().take(3).cloned().collect(),
        sr: sr as i32,
        hit_count: valid_onsets.len() as i32,
        shape_type: shape_type.to_string(),
        string_model: String::new(), // filled by FFI wrapper
    })
}

fn analyze_physics_report(matched_peaks: &[MatchedPeak], q_factor: f32, decay_rate: f32, attack_time_ms: f32) -> PhysicsReport {
    let mut report = PhysicsReport {
        tension_main: 0.0,
        tension_cross: 0.0,
        pressure_balance: 0.0,
        inharmonicity_slope: 0.0,
        modal_deviation: "数据不足 (未检测到足够的高阶模态)".to_string(),
        shape_diagnosis: "数据不足".to_string(),
        q_factor,
        uniformity_score: ((q_factor - 15.0) / (55.0 - 15.0) * 100.0).clamp(0.0, 100.0),
        decay_rate,
        elasticity: if decay_rate < 15.0 {
            "极佳 (新线或高弹线，内部摩擦小)".to_string()
        } else if decay_rate < 30.0 {
            "良好 (处于正常使用寿命)".to_string()
        } else {
            "老化/发木 (内部阻尼大，建议换线)".to_string()
        },
        attack_time_ms,
        feel_score: (100.0 * (8.0 - attack_time_ms) / (8.0 - 1.5)).clamp(0.0, 100.0),
        feel_diagnosis: if attack_time_ms > 12.0 {
            "数据异常 (检测到超长瞬态，疑似使用手指敲击)".to_string()
        } else if (100.0 * (8.0 - attack_time_ms) / (8.0 - 1.5)) >= 60.0 {
            "偏硬/清脆 (起振极快，适合发力扣杀与平抽)".to_string()
        } else {
            "偏软/持球 (驻留时间长，适合拉吊与网前控制)".to_string()
        },
        resonance_warning: "".to_string(),
        r2_obs: None,
        r2_theory: 0.0,
        power_kjs: 0.0,
        rebound_speed_ms: 0.0,
        power_control_balance: String::new(),
    };
    
    let f1 = matched_peaks[0].freq;
    let mut deviations = Vec::new();
    let mut resonance_warnings = Vec::new();
    
    for peak in matched_peaks {
        if peak.name == "f1 (0,1)" { continue; }
        
        let theo_freq = f1 * peak.ratio;
        let rel_dev = (peak.freq - theo_freq) / theo_freq;
        
        if rel_dev < -0.10 || rel_dev > 0.12 {
            resonance_warnings.push(format!("⚠️ {} 峰频移异常 (偏差 {:.1}%)，疑似遭遇拍框共振杂化，已剔除。", peak.name, rel_dev * 100.0));
        } else {
            deviations.push((peak.ratio, rel_dev));
        }
    }
    
    report.resonance_warning = resonance_warnings.join(" ");
    
    let high_order_devs: Vec<f32> = deviations.iter()
        .filter(|&&(r, _)| r > 2.0)
        .map(|&(_, dev)| dev)
        .collect();
        
    if !high_order_devs.is_empty() {
        let avg_high_dev: f32 = high_order_devs.iter().sum::<f32>() / high_order_devs.len() as f32;
        report.inharmonicity_slope = avg_high_dev;
        let abs_avg = avg_high_dev.abs();
        report.modal_deviation = if abs_avg > 0.03 {
            "偏移较大 (拍框形状与圆膜差异显著，或拍框共振干扰)".to_string()
        } else if abs_avg > 0.01 {
            "中等偏移 (典型等距拍头形状影响)".to_string()
        } else {
            "偏移极小 (接近理想圆膜)".to_string()
        };
    }
    
    // Shape diagnosis based on f2 dev
    for peak in matched_peaks {
        if peak.name == "f2 (1,1)" {
            let theo_freq = f1 * peak.ratio;
            let rel_dev = (peak.freq - theo_freq) / theo_freq;
            report.shape_diagnosis = if rel_dev < -0.005 {
                "横向拉伸 (横线张力偏低/竖线相对偏高)".to_string()
            } else if rel_dev > 0.005 {
                "纵向拉伸 (横线张力偏高/竖线相对偏低)".to_string()
            } else {
                "接近理想平衡".to_string()
            };
            break;
        }
    }
    
    report
}

fn calculate_joint_tension_impl(matched_peaks: &[MatchedPeak], mu: f32, l_eff: f32, strings_n: f32) -> f32 {
    let f1 = matched_peaks[0].freq;
    let f1_mag = matched_peaks[0].mag + 1e-10;
    let mut sum_weighted_f1 = 0.0f32;
    let mut sum_weights = 0.0f32;
    
    for peak in matched_peaks {
        if peak.name == "f2 (1,1)" { continue; }
        
        // Exclude resonance-hybridized peaks directly by deviation (equivalent to warning logic)
        if peak.name != "f1 (0,1)" {
            let theo_freq = f1 * peak.ratio;
            let rel_dev = (peak.freq - theo_freq) / theo_freq;
            if rel_dev < -0.10 || rel_dev > 0.12 {
                continue; // Excluded!
            }
        }
        
        let w_mag = peak.mag / f1_mag;
        let position_weight = if peak.name == "f1 (0,1)" { 1.0 } else { 0.4 };
        let f1_est = peak.freq / peak.ratio;
        let final_weight = w_mag * position_weight;
        
        sum_weighted_f1 += f1_est * final_weight;
        sum_weights += final_weight;
    }
    
    if sum_weights == 0.0 {
        return calculate_lbs(f1, mu, l_eff, strings_n);
    }
    
    calculate_lbs(sum_weighted_f1 / sum_weights, mu, l_eff, strings_n)
}

fn analyze_multi_point_impl(
    center_y: &[f32],
    top_y: Option<&[f32]>,
    side_y: Option<&[f32]>,
    sr: usize,
    shape_type: &str,
    mu: f32,
    string_model: &str,
    l_eff: f32,
    strings_n: f32,
) -> Result<MultiPointResult, String> {
    let mut center_res = analyze_audio_impl(center_y, sr, shape_type, mu, l_eff, strings_n)?;
    center_res.string_model = string_model.to_string();
    
    let mut report = MultiPointResult {
        center: center_res.clone(),
        top: None,
        side: None,
        is_multi_point: false,
        top_health: 100.0,
        side_health: 100.0,
        tension_top_lbs: center_res.tension_lbs,
        tension_side_lbs: center_res.tension_lbs,
        center_warning: "".to_string(),
        top_warning: "".to_string(),
        side_warning: "".to_string(),
    };
    
    let f1_center = center_res.f1;
    let r2_theory = if shape_type.contains("平头拍") { 1.590 } else { 1.620 };
    
    // Validate center position
    let pos_center = detect_tap_position(&center_res.matched_peaks);
    if pos_center == "side" {
        report.center_warning = "⚠️ 检出上传错位：中心主音频被检测为【拍侧（3/9点）】敲击声，测得的基准磅数可能会严重偏高！请重新录制拍面中心位置。".to_string();
    }
    
    // Analyze Top position
    if let Some(t_y) = top_y {
        if let Ok(mut top_res) = analyze_audio_impl(t_y, sr, shape_type, mu, l_eff, strings_n) {
            top_res.string_model = string_model.to_string();
            report.is_multi_point = true;
            report.top = Some(top_res.clone());
            
            let pos_top = detect_tap_position(&top_res.matched_peaks);
            if pos_top == "side" {
                report.top_health = 100.0;
                report.tension_top_lbs = center_res.tension_lbs;
                report.top_warning = "⚠️ 检出上传错位：拍头（12点）检测为【拍侧（3/9点）】敲击声，已自动校准为中心磅数，不作偏低误扣。".to_string();
            } else {
                let f4_data = top_res.matched_peaks.iter().find(|p| p.name == "f4 (0,2)");
                if let Some(f4) = f4_data {
                    let r4_obs = f4.freq / f1_center;
                    let r4_theory = 2.295;
                    let dev = (r4_obs - r4_theory) / r4_theory;
                    let health = (1.0 + 2.0 * dev) * 100.0;
                    report.top_health = health.clamp(50.0, 100.0);
                } else {
                    report.top_health = 100.0;
                }
                report.tension_top_lbs = center_res.tension_lbs * (report.top_health / 100.0);
            }
        } else {
            report.top_health = 100.0;
            report.tension_top_lbs = center_res.tension_lbs;
            report.top_warning = "⚠️ 拍头（12点）：未能在音频中检测到清晰的敲击声。".to_string();
        }
    }
    
    // Analyze Side position
    if let Some(s_y) = side_y {
        if let Ok(mut side_res) = analyze_audio_impl(s_y, sr, shape_type, mu, l_eff, strings_n) {
            side_res.string_model = string_model.to_string();
            report.is_multi_point = true;
            report.side = Some(side_res.clone());
            
            let pos_side = detect_tap_position(&side_res.matched_peaks);
            if pos_side != "side" {
                report.side_health = 100.0;
                report.tension_side_lbs = center_res.tension_lbs;
                report.side_warning = "⚠️ 检出上传错位：拍侧（3/9点）检测为【中心/拍头】敲击声，已自动对齐中心基准。".to_string();
            } else {
                let f2_data = side_res.matched_peaks.iter().find(|p| p.name == "f2 (1,1)");
                if let Some(f2) = f2_data {
                    let r2_obs = f2.freq / f1_center;
                    let dev = (r2_obs - r2_theory) / r2_theory;
                    let health = (1.0 + 2.0 * dev) * 100.0;
                    report.side_health = health.clamp(50.0, 100.0);
                    
                    // Joint Multi-point Solver: Use the clean f2 from the Side audio
                    // to override/calculate the center tension main/cross split!
                    let is_flat_head = shape_type.contains("平头拍");
                    let h_eff = if is_flat_head { 0.245 } else { 0.250 };
                    let w_eff = if is_flat_head { 0.195 } else { 0.190 };
                    let hw_ratio = h_eff / w_eff;
                    let b_coeff = hw_ratio * hw_ratio;
                    let a_coeff = r2_theory * r2_theory - b_coeff;
                    
                    let ratio_obs_sq = r2_obs * r2_obs;
                    let mut x = (ratio_obs_sq - a_coeff) / b_coeff;
                    x = x.clamp(0.65, 1.35);
                    
                    let joint_tension = report.center.joint_tension_lbs;
                    let t_main = 2.0 * joint_tension / (1.0 + x);
                    let t_cross = x * t_main;
                    
                    // Update center physics report values with side-f2 derived split!
                    report.center.physics_report.tension_main = t_main;
                    report.center.physics_report.tension_cross = t_cross;
                    report.center.physics_report.pressure_balance = x;
                    report.center.physics_report.r2_obs = Some(r2_obs);
                    
                    // Update shape diagnosis!
                    report.center.physics_report.shape_diagnosis = if dev < -0.005 {
                        "横向拉伸 (横线张力偏低/竖线相对偏高)".to_string()
                    } else if dev > 0.005 {
                        "纵向拉伸 (横线张力偏高/竖线相对偏低)".to_string()
                    } else {
                        "接近理想平衡".to_string()
                    };
                } else {
                    report.side_health = 100.0;
                    report.side_warning = "⚠️ 拍侧（3/9点）：已录音，但未检测到 f2 (1,1) 非对称频偏，无法解耦横竖线。请靠近拍框边缘轻敲。".to_string();
                }
                report.tension_side_lbs = center_res.tension_lbs * (report.side_health / 100.0);
            }
        } else {
            report.side_health = 100.0;
            report.tension_side_lbs = center_res.tension_lbs;
            report.side_warning = "⚠️ 拍侧（3/9点）：未能在音频中检测到清晰的敲击声。".to_string();
        }
    }
    
    Ok(report)
}

// FFI Wrappers for flutter_rust_bridge
pub fn analyze_audio(y: Vec<f32>, sr: usize, shape_type: String, string_model: String) -> Result<AudioResult, String> {
    let (mu, l_eff, strings_n) = parse_string_model(&string_model);
    let mut result = analyze_audio_impl(&y, sr, &shape_type, mu, l_eff, strings_n)?;
    result.string_model = string_model;
    Ok(result)
}

pub fn analyze_multi_point(
    center_y: Vec<f32>,
    top_y: Option<Vec<f32>>,
    side_y: Option<Vec<f32>>,
    sr: usize,
    shape_type: String,
    string_model: String,
) -> Result<MultiPointResult, String> {
    let (mu, l_eff, strings_n) = parse_string_model(&string_model);
    analyze_multi_point_impl(
        &center_y,
        top_y.as_deref(),
        side_y.as_deref(),
        sr,
        &shape_type,
        mu,
        &string_model,
        l_eff,
        strings_n,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_physics_engine_accuracy() {
        let sr = 48000;
        let duration = 0.6; // 600ms
        let num_samples = (sr as f32 * duration) as usize;
        
        let f1_target = 1010.5; // fractional Hz to test parabolic interpolation
        let f2_target = f1_target * 1.590; // f2 (1,1) mode
        let f4_target = f1_target * 2.295; // f4 (0,2) mode
        let decay_target = 12.0;
        
        // Generate synthetic racket tap signal
        let mut y = vec![0.0f32; num_samples];
        for i in 0..num_samples {
            let t = i as f32 / sr as f32;
            let env = (-decay_target * t).exp();
            // Tap has an attack rise (e.g. 2ms linear ramp at start)
            let attack = if t < 0.002 { t / 0.002 } else { 1.0 };
            
            let sig_f1 = (2.0 * PI * f1_target * t).sin();
            let sig_f2 = 0.15 * (2.0 * PI * f2_target * t).sin();
            let sig_f4 = 0.08 * (2.0 * PI * f4_target * t).sin();
            
            y[i] = env * attack * (sig_f1 + sig_f2 + sig_f4);
        }
        
        // Analyze the synthetic signal (using default BG65 string)
        let result = analyze_audio(y, sr, "平头拍 (Isometric)".to_string(), "BG65".to_string());
        assert!(result.is_ok(), "Audio analysis failed: {:?}", result.err());
        
        let report = result.unwrap();
        println!("Detected f1: {} Hz (Target: {} Hz)", report.f1, f1_target);
        println!("Tension: {} lbs", report.tension_lbs);
        println!("Decay Rate: {}", report.physics_report.decay_rate);
        println!("Power: {} kJ/s, Speed: {} m/s", report.physics_report.power_kjs, report.physics_report.rebound_speed_ms);
        println!("Balance: {}", report.physics_report.power_control_balance);
        println!("String Model: {}", report.string_model);
        
        // Check that f1 is detected with high precision (error < 0.5 Hz)
        assert!((report.f1 - f1_target).abs() < 0.5, "f1 error too large: {}", (report.f1 - f1_target).abs());
        
        // Check that f2 and f4 are matched correctly
        let has_f2 = report.matched_peaks.iter().any(|p| p.name == "f2 (1,1)");
        let has_f4 = report.matched_peaks.iter().any(|p| p.name == "f4 (0,2)");
        assert!(has_f2, "Failed to match f2 peak");
        assert!(has_f4, "Failed to match f4 peak");
        
        // Check that decay rate is reasonably close to target
        assert!((report.physics_report.decay_rate - decay_target).abs() < 1.0, "Decay rate deviation too large");
        
        // Check power-control estimation is populated
        assert!(report.physics_report.power_kjs > 0.0, "Power should be positive");
        assert!(report.physics_report.rebound_speed_ms > 0.0, "Speed should be positive");
        assert!(!report.physics_report.power_control_balance.is_empty(), "Power-control balance should not be empty");
        
        // Check string model is passed through
        assert_eq!(report.string_model, "BG65");
    }
    
    #[test]
    fn test_2d_rayleigh_ritz_split() {
        let sr = 48000;
        let duration = 0.6;
        let num_samples = (sr as f32 * duration) as usize;
        
        let f1_target = 1000.0;
        // Case 1: T_cross < T_main (f2 ratio lower than theoretical 1.590)
        let f2_low = f1_target * 1.540; 
        
        let mut y = vec![0.0f32; num_samples];
        for i in 0..num_samples {
            let t = i as f32 / sr as f32;
            let env = (-15.0 * t).exp();
            let sig_f1 = (2.0 * PI * f1_target * t).sin();
            let sig_f2 = 0.15 * (2.0 * PI * f2_low * t).sin();
            y[i] = env * (sig_f1 + sig_f2);
        }
        
        let result = analyze_audio(y, sr, "平头拍 (Isometric)".to_string(), "BG65".to_string()).unwrap();
        println!("Low cross: Main={} lbs, Cross={} lbs", result.physics_report.tension_main, result.physics_report.tension_cross);
        assert!(result.physics_report.tension_main > result.physics_report.tension_cross, "Main tension should be greater than Cross when f2 ratio is low");
        
        // Case 2: T_cross > T_main (f2 ratio higher than theoretical 1.590)
        let f2_high = f1_target * 1.640; 
        let mut y_high = vec![0.0f32; num_samples];
        for i in 0..num_samples {
            let t = i as f32 / sr as f32;
            let env = (-15.0 * t).exp();
            let sig_f1 = (2.0 * PI * f1_target * t).sin();
            let sig_f2 = 0.15 * (2.0 * PI * f2_high * t).sin();
            y_high[i] = env * (sig_f1 + sig_f2);
        }
        let result_high = analyze_audio(y_high, sr, "平头拍 (Isometric)".to_string(), "BG65".to_string()).unwrap();
        println!("High cross: Main={} lbs, Cross={} lbs", result_high.physics_report.tension_main, result_high.physics_report.tension_cross);
        assert!(result_high.physics_report.tension_main < result_high.physics_report.tension_cross, "Cross tension should be greater than Main when f2 ratio is high");
    }
    
    #[test]
    fn test_multi_point_joint_solver() {
        let sr = 48000;
        let duration = 0.6;
        let num_samples = (sr as f32 * duration) as usize;
        
        let f1_target = 1000.0;
        // Center only has f1 and f4 (f2 missing/not excited)
        let f4_target = f1_target * 2.295;
        let mut y_center = vec![0.0f32; num_samples];
        for i in 0..num_samples {
            let t = i as f32 / sr as f32;
            let env = (-15.0 * t).exp();
            let sig_f1 = (2.0 * PI * f1_target * t).sin();
            let sig_f4 = 0.08 * (2.0 * PI * f4_target * t).sin();
            y_center[i] = env * (sig_f1 + sig_f4);
        }
        
        // Side audio has strong f2 which is split high (T_cross > T_main)
        // A real side hit has very quiet f1 (near node) and loud f2 (near anti-node).
        let f2_side_high = f1_target * 1.640;
        let mut y_side = vec![0.0f32; num_samples];
        for i in 0..num_samples {
            let t = i as f32 / sr as f32;
            let env = (-15.0 * t).exp();
            let sig_f1 = 0.2 * (2.0 * PI * f1_target * t).sin();
            let sig_f2 = 0.8 * (2.0 * PI * f2_side_high * t).sin();
            y_side[i] = env * (sig_f1 + sig_f2);
        }
        
        // Run joint solver (Center + Side)
        let result = analyze_multi_point(
            y_center.clone(),
            None,
            Some(y_side),
            sr,
            "平头拍 (Isometric)".to_string(),
            "BG65".to_string(),
        ).unwrap();
        
        // The joint solver should have updated Center's tension_main and tension_cross
        // using the f2 extracted from the Side recording!
        println!("Joint Solver Center: Main={} lbs, Cross={} lbs", result.center.physics_report.tension_main, result.center.physics_report.tension_cross);
        assert!(result.center.physics_report.tension_main < result.center.physics_report.tension_cross, "Cross tension in center report should be greater than Main because side audio detected high f2");
        assert!(result.center.physics_report.r2_obs.is_some(), "r2_obs should be populated in center report from side audio");
    }
    
    #[test]
    fn test_mu_calculation_by_material() {
        // BG65 Nylon 0.70mm: μ = 1100 * π * (0.35e-3)^2 = 4.234e-4
        let mu_bg65 = get_mu_for_string("BG65");
        let expected_bg65 = 1100.0 * PI * (0.35e-3_f32).powi(2);
        assert!((mu_bg65 - expected_bg65).abs() < 1e-7, "BG65 mu mismatch: {} vs {}", mu_bg65, expected_bg65);
        
        // BG66 Nylon 0.66mm: should be smaller than BG65
        let mu_bg66 = get_mu_for_string("BG66");
        assert!(mu_bg66 < mu_bg65, "BG66 should have smaller mu than BG65");
        
        // Kevlar 0.70mm: should be larger than BG65 due to higher density
        let mu_kevlar = get_mu_for_string("Kevlar");
        assert!(mu_kevlar > mu_bg65, "Kevlar should have larger mu than BG65 Nylon");
        
        // Default fallback
        let mu_default = get_mu_for_string("UnknownString");
        assert_eq!(mu_default, DEFAULT_MU, "Unknown string should use default mu");
    }
}
