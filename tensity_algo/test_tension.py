def calc(r2_obs, joint):
    r2_theory = 1.590
    delta_t = (r2_theory - r2_obs) * 65.0
    t_cross = joint + delta_t / 2
    t_main = joint - delta_t / 2
    pb = (t_cross / t_main) * 1.263
    print(f"r2: {r2_obs}, main: {t_main:.1f}, cross: {t_cross:.1f}, pb: {pb:.2f}")

calc(1.558, 23.2)
calc(1.590, 23.2)
calc(1.610, 23.2)
