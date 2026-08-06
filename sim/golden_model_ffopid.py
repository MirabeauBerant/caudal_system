#!/usr/bin/env python3
"""golden_model_ffopid.py — Bit-accurate FOPID golden model for RTL verification.

Oustaloup approx → Tustin discretize (Biquads/SOS) → Q8.16 coeffs → IIR simulation.
Fuzzy supervisor adjusts Kp/Ki/Kd online. Test vector gen for SV testbench.
"""

import argparse
import csv
import sys
import numpy as np
from scipy import signal

# ══════════════════════════════════════════════════════════════════════════════
#  FIXED-POINT UTILITIES
# ══════════════════════════════════════════════════════════════════════════════

def float_to_q8_16(val):
    """Float → Q8.16 signed 24-bit integer. Saturates at ±(2^23-1)."""
    raw = int(round(val * (1 << 16)))
    return max(-(1 << 23), min((1 << 23) - 1, raw))

def float_to_q8_8(val):
    """Float → Q8.8 signed 16-bit integer. Saturates at ±(2^15-1)."""
    raw = int(round(val * (1 << 8)))
    return max(-(1 << 15), min((1 << 15) - 1, raw))

def q8_16_to_float(val):
    """Q8.16 signed 24-bit integer → float."""
    if val >= (1 << 23):
        val -= (1 << 24)
    return val / (1 << 16)

def q8_8_to_float(val):
    """Q8.8 signed 16-bit integer → float."""
    if val >= (1 << 15):
        val -= (1 << 16)
    return val / (1 << 8)

def saturate_q8_8(val):
    """Saturate to Q8.8 range [-32768, 32767]."""
    return max(-(1 << 15), min((1 << 15) - 1, val))

def saturate_q16_16(val):
    """Saturate to Q16.16 range (32-bit)."""
    return max(-(1 << 31), min((1 << 31) - 1, val))


# ══════════════════════════════════════════════════════════════════════════════
#  OUSTALOUP RECURSIVE APPROXIMATION
# ══════════════════════════════════════════════════════════════════════════════

def oustaloup_approx(alpha, N=3, wb=0.001, wh=1.0):
    """Oustaloup recursive approx of s^alpha. Returns scipy.signal.TransferFunction.

    alpha>0 → differentiator, alpha<0 → integrator.
    N = approx order (2N+1 poles/zeros in continuous domain).
    wb, wh = frequency band of validity [rad/s]. (wh reduced to 1.0 to prevent Nyquist violation)
    """
    wu = wh / np.sqrt((wh / wb) ** alpha)
    wl = wb * np.sqrt((wh / wb) ** alpha)

    K = wh ** alpha
    zeros = []
    poles = []
    for k in range(-N, N + 1):
        wz = wb * (wh / wb) ** ((k + N + 0.5 * (1 - alpha)) / (2 * N + 1))
        wp = wb * (wh / wb) ** ((k + N + 0.5 * (1 + alpha)) / (2 * N + 1))
        zeros.append(-wz)
        poles.append(-wp)

    num_poly = np.array([1.0])
    for z in zeros:
        num_poly = np.convolve(num_poly, [1.0, -z])

    den_poly = np.array([1.0])
    for p in poles:
        den_poly = np.convolve(den_poly, [1.0, -p])

    s_test = 1j * 1.0
    num_val = np.polyval(num_poly, s_test)
    den_val = np.polyval(den_poly, s_test)
    actual_gain = np.abs(num_val / den_val)
    desired_gain = np.abs((1j * 1.0) ** alpha)
    K_correction = desired_gain / actual_gain

    num_poly = num_poly * K_correction
    return signal.TransferFunction(num_poly, den_poly)


def discretize_tustin(tf_cont, Ts=0.01):
    """Tustin (bilinear) discretization. Returns SOS (Second-Order Sections)."""
    z, p, k = signal.tf2zpk(tf_cont.num, tf_cont.den)
    zd, pd, kd = signal.bilinear_zpk(z, p, k, fs=1.0/Ts)
    sos = signal.zpk2sos(zd, pd, kd)
    return sos


# ══════════════════════════════════════════════════════════════════════════════
#  SYSTEMVERILOG EXPORT
# ══════════════════════════════════════════════════════════════════════════════

def export_sv_rom(sos, name, filename=None):
    """Generate SV localparam arrays for SOS IIR coefficients in Q8.16."""
    lines = []
    lines.append(f"  // {name} SOS coefficients (Q8.16, 24-bit signed)")
    lines.append(f"  // Sections: {len(sos)}")
    
    b_q = []
    a_q = []
    for sec in sos:
        b_q.extend([float_to_q8_16(sec[0]), float_to_q8_16(sec[1]), float_to_q8_16(sec[2])])
        a_q.extend([float_to_q8_16(sec[4]), float_to_q8_16(sec[5])])
        
    b_hex = [f"24'sh{v & 0xFFFFFF:06X}" for v in b_q]
    a_hex = [f"24'sh{v & 0xFFFFFF:06X}" for v in a_q]
    
    lines.append(f"  localparam logic signed [23:0] COEFF_B_{name.upper()} [0:{len(b_hex)-1}] = '{{{', '.join(b_hex)}}};")
    lines.append(f"  localparam logic signed [23:0] COEFF_A_{name.upper()} [0:{len(a_hex)-1}] = '{{{', '.join(a_hex)}}};")
    lines.append("")
    
    text = "\n".join(lines)
    if filename:
        with open(filename, 'a') as f:
            f.write(text + "\n")
    return text


# ══════════════════════════════════════════════════════════════════════════════
#  IIR FILTER — FIXED-POINT (Biquad / SOS Cascade)
# ══════════════════════════════════════════════════════════════════════════════

class IIR_FixedPoint:
    """Bit-accurate IIR filter in Q8.8 data / Q8.16 coefficients using Biquads (SOS).
    State variables in Q8.16 for higher precision to avoid limit cycles."""
    
    def __init__(self, sos_float):
        self.n_sections = len(sos_float)
        self.b_q = []
        self.a_q = []
        for sec in sos_float:
            self.b_q.append([float_to_q8_16(sec[0]), float_to_q8_16(sec[1]), float_to_q8_16(sec[2])])
            self.a_q.append([float_to_q8_16(sec[4]), float_to_q8_16(sec[5])])
        # State w[n] in Q8.16: 2 delays per section
        self.w = [[0, 0] for _ in range(self.n_sections)]

    def reset(self):
        self.w = [[0, 0] for _ in range(self.n_sections)]

    def step(self, x_q8_8):
        # Input to first section Q8.8 -> scaled to Q8.16 for internal Biquad processing
        curr_in = x_q8_8 << 8
        
        for k in range(self.n_sections):
            b0, b1, b2 = self.b_q[k]
            a1, a2 = self.a_q[k]
            w1, w2 = self.w[k]
            
            # Direct form II transposed Biquad
            y_ext = (b0 * curr_in) + (w1 << 16)
            y_q = (y_ext + (1 << 15)) >> 16
            
            w1_new = (b1 * curr_in) - (a1 * y_q) + (w2 << 16)
            self.w[k][0] = saturate_q16_16((w1_new + (1 << 15)) >> 16)
            
            w2_new = (b2 * curr_in) - (a2 * y_q)
            self.w[k][1] = saturate_q16_16((w2_new + (1 << 15)) >> 16)
            
            curr_in = y_q # output becomes input to next section
            
        # output is Q8.16, convert back to Q8.8 with rounding
        out_q8_8 = (curr_in + (1 << 7)) >> 8
        return saturate_q8_8(out_q8_8)


# ══════════════════════════════════════════════════════════════════════════════
#  FOPID CONTROLLER — FIXED-POINT
# ══════════════════════════════════════════════════════════════════════════════

class FOPID_FixedPoint:
    """Fractional-Order PID using SOS Biquads."""

    def __init__(self, Kp=1.5, Ki=0.8, Kd=0.3, lambda_val=0.7, mu_val=0.4,
                 Ts=0.01, N_oust=3, wb=0.001, wh=1.0):
        self.Ts = Ts
        self.Kp_q = float_to_q8_16(Kp)
        self.Ki_q = float_to_q8_16(Ki)
        self.Kd_q = float_to_q8_16(Kd)

        tf_int = oustaloup_approx(-lambda_val, N=N_oust, wb=wb, wh=wh)
        tf_dif = oustaloup_approx(mu_val, N=N_oust, wb=wb, wh=wh)

        self.sos_int = discretize_tustin(tf_int, Ts)
        self.sos_dif = discretize_tustin(tf_dif, Ts)

        self.iir_int = IIR_FixedPoint(self.sos_int)
        self.iir_dif = IIR_FixedPoint(self.sos_dif)

    def update_gains(self, dKp, dKi, dKd):
        """Update gains in purely integer arithmetic (emulating Q8.16 registers)."""
        self.Kp_q += float_to_q8_16(dKp)
        self.Ki_q += float_to_q8_16(dKi)
        self.Kd_q += float_to_q8_16(dKd)
        self.Kp_q = max(0, self.Kp_q)
        self.Ki_q = max(0, self.Ki_q)
        self.Kd_q = max(0, self.Kd_q)

    def reset(self):
        self.iir_int.reset()
        self.iir_dif.reset()

    def step(self, error_q8_8):
        u_p = (self.Kp_q * error_q8_8 + (1 << 15)) >> 16
        int_out = self.iir_int.step(error_q8_8)
        u_i = (self.Ki_q * int_out + (1 << 15)) >> 16
        dif_out = self.iir_dif.step(error_q8_8)
        u_d = (self.Kd_q * dif_out + (1 << 15)) >> 16

        u_total = u_p + u_i + u_d
        return saturate_q8_8(u_total)


# ══════════════════════════════════════════════════════════════════════════════
#  FUZZY SUPERVISOR
# ══════════════════════════════════════════════════════════════════════════════

def trimf(x, params):
    a, b, c = params
    if x <= a or x >= c:
        return 0.0
    elif x <= b:
        return (x - a) / (b - a) if b != a else 1.0
    else:
        return (c - x) / (c - b) if c != b else 1.0

def fuzzy_supervisor(error_q8_8, delta_error_q8_8):
    e = float(error_q8_8)
    de = float(delta_error_q8_8)

    ERR_BP = [
        [-7680, -4608, -1536],
        [-4608, -1536,     0],
        [-1536,     0,  1536],
        [    0,  1536,  4608],
        [ 1536,  4608,  7680],
    ]
    DRV_BP = [
        [-4096, -2048,    0],
        [-2048,     0, 2048],
        [    0,  2048, 4096],
    ]

    mu_err = [trimf(e, bp) for bp in ERR_BP]
    mu_drv = [trimf(de, bp) for bp in DRV_BP]

    TS_dKp = [
        [ 0.50,  0.40,  0.25],
        [ 0.25,  0.15,  0.00],
        [ 0.10,  0.00, -0.10],
        [ 0.00, -0.15, -0.25],
        [-0.25, -0.40, -0.50],
    ]
    TS_dKi = [
        [ 0.30,  0.20,  0.10],
        [ 0.15,  0.08,  0.00],
        [ 0.05,  0.00, -0.05],
        [ 0.00, -0.08, -0.15],
        [-0.10, -0.20, -0.30],
    ]
    TS_dKd = [
        [ 0.15,  0.10,  0.05],
        [ 0.08,  0.04,  0.00],
        [ 0.02,  0.00, -0.02],
        [ 0.00, -0.04, -0.08],
        [-0.05, -0.10, -0.15],
    ]

    num_kp = 0.0
    num_ki = 0.0
    num_kd = 0.0
    den = 0.0

    for i in range(5):
        for j in range(3):
            w = min(mu_err[i], mu_drv[j])
            if w > 0:
                num_kp += w * TS_dKp[i][j]
                num_ki += w * TS_dKi[i][j]
                num_kd += w * TS_dKd[i][j]
                den += w

    if den > 1e-12:
        return num_kp / den, num_ki / den, num_kd / den
    else:
        return 0.0, 0.0, 0.0


# ══════════════════════════════════════════════════════════════════════════════
#  TEST VECTOR GENERATION
# ══════════════════════════════════════════════════════════════════════════════

def generate_test_vectors(filename="test_vectors_fopid.csv", num_steps=1000,
                          Kp=1.5, Ki=0.8, Kd=0.3, lambda_val=0.7, mu_val=0.4,
                          Ts=0.01):
    ctrl = FOPID_FixedPoint(Kp, Ki, Kd, lambda_val, mu_val, Ts)

    sp_q = float_to_q8_8(5.0)
    flow_q = 0
    prev_error_q = 0

    rows = []
    np.random.seed(42)

    for step in range(num_steps):
        error_q = saturate_q8_8(sp_q - flow_q)
        delta_error_q = saturate_q8_8(error_q - prev_error_q)

        dKp, dKi, dKd = fuzzy_supervisor(error_q, delta_error_q)
        ctrl.update_gains(dKp * 0.01, dKi * 0.01, dKd * 0.01)

        u_q = ctrl.step(error_q)

        # Plant model (Q8.8 arithmetic)
        # flow += (0.3 * Ts)*(u - flow) + noise
        GAIN = int(0.3 * Ts * 256)
        if GAIN == 0: GAIN = 1 # Avoid exactly 0 if Ts is very small
        
        noise_q = int(np.random.normal(0, 1) * (1 << 3))
        noise_q = saturate_q8_8(noise_q)

        diff = saturate_q8_8(u_q - flow_q)
        delta_flow = (GAIN * diff) >> 8
        flow_q = saturate_q8_8(flow_q + delta_flow + noise_q)

        rows.append([
            step, sp_q, flow_q, error_q, delta_error_q,
            float_to_q8_8(dKp), float_to_q8_8(dKi), float_to_q8_8(dKd),
            u_q
        ])
        prev_error_q = error_q

    if filename is not None:
        with open(filename, 'w', newline='') as f:
            writer = csv.writer(f)
            writer.writerow([
                "step", "setpoint_q8_8", "measured_q8_8", "error_q8_8",
                "delta_error_q8_8", "delta_kp_q8_8", "delta_ki_q8_8",
                "delta_kd_q8_8", "u_control_q8_8"
            ])
            writer.writerows(rows)
        print(f"[OK] {num_steps} test vectors -> {filename}")

    return rows


# ══════════════════════════════════════════════════════════════════════════════
#  COMPARE RTL OUTPUT vs GOLDEN MODEL
# ══════════════════════════════════════════════════════════════════════════════

def compare_rtl(rtl_csv, Kp=1.5, Ki=0.8, Kd=0.3, lambda_val=0.7, mu_val=0.4,
                Ts=0.01):
    golden = generate_test_vectors(
        filename=None, Kp=Kp, Ki=Ki, Kd=Kd,
        lambda_val=lambda_val, mu_val=mu_val, Ts=Ts
    )

    rtl_rows = []
    with open(rtl_csv, 'r') as f:
        reader = csv.reader(f)
        next(reader)
        for row in reader:
            rtl_rows.append([int(x) for x in row])

    max_err = 0
    mismatches = 0
    n = min(len(golden), len(rtl_rows))

    for i in range(n):
        g_u = golden[i][8]
        r_u = rtl_rows[i][8] if len(rtl_rows[i]) > 8 else 0
        err = abs(g_u - r_u)
        if err > max_err:
            max_err = err
        if err > 1:
            mismatches += 1
            if mismatches <= 10:
                print(f"  MISMATCH step {i}: golden={g_u}, rtl={r_u}, diff={err}")

    print(f"\n[COMPARE] {n} steps, max_err={max_err} LSB, mismatches={mismatches}")
    if max_err <= 1:
        print("[PASS] Bit-accurate within ±1 LSB")
    elif max_err <= 4:
        print("[WARN] Within ±4 LSB — check rounding modes")
    else:
        print("[FAIL] Significant deviation — debug required")

    return max_err, mismatches


# ══════════════════════════════════════════════════════════════════════════════
#  COEFFICIENT REPORT
# ══════════════════════════════════════════════════════════════════════════════

def print_coefficients(lambda_val=0.7, mu_val=0.4, N=3, Ts=0.01,
                       wb=0.001, wh=1.0, sv_file="fopid_coefficients.sv"):
    print("=" * 70)
    print(f"FOPID Oustaloup SOS Biquads - lambda={lambda_val}, mu={mu_val}, N={N}")
    print(f"Ts={Ts}s, wb={wb}, wh={wh} rad/s")
    print("=" * 70)

    tf_int = oustaloup_approx(-lambda_val, N=N, wb=wb, wh=wh)
    sos_int = discretize_tustin(tf_int, Ts)
    print(f"\n--- Integrator s^(-{lambda_val}) SOS ---")
    for i, s in enumerate(sos_int): print(f"Sec {i}: b={s[0:3]}, a={s[3:6]}")

    tf_dif = oustaloup_approx(mu_val, N=N, wb=wb, wh=wh)
    sos_dif = discretize_tustin(tf_dif, Ts)
    print(f"\n--- Differentiator s^(+{mu_val}) SOS ---")
    for i, s in enumerate(sos_dif): print(f"Sec {i}: b={s[0:3]}, a={s[3:6]}")

    with open(sv_file, 'w', encoding='utf-8') as f:
        f.write(f"// Auto-generated FOPID SOS coefficients - DO NOT EDIT\n")
        f.write(f"// lambda={lambda_val}, mu={mu_val}, N={N}, Ts={Ts}s\n")
        f.write(f"// wb={wb}, wh={wh} rad/s\n\n")
        f.write(f"package fopid_coeffs_pkg;\n\n")

    export_sv_rom(sos_int, "INT", sv_file)
    export_sv_rom(sos_dif, "DIF", sv_file)

    with open(sv_file, 'a') as f:
        f.write(f"endpackage : fopid_coeffs_pkg\n")
    print(f"\n[OK] SV coefficients -> {sv_file}")


# ══════════════════════════════════════════════════════════════════════════════
#  SIMULATION WITH PLOT
# ══════════════════════════════════════════════════════════════════════════════

def run_simulation(num_steps=1000, Kp=1.5, Ki=0.8, Kd=0.3,
                   lambda_val=0.7, mu_val=0.4, Ts=0.01):
    rows = generate_test_vectors(
        filename="test_vectors_fopid.csv",
        num_steps=num_steps, Kp=Kp, Ki=Ki, Kd=Kd,
        lambda_val=lambda_val, mu_val=mu_val, Ts=Ts
    )

    steps = [r[0] for r in rows]
    sp = [q8_8_to_float(r[1]) for r in rows]
    meas = [q8_8_to_float(r[2]) for r in rows]
    err = [q8_8_to_float(r[3]) for r in rows]
    u_ctrl = [q8_8_to_float(r[8]) for r in rows]

    print(f"\nStep Response Summary (float):")
    print(f"  Setpoint: {sp[0]:.3f} L/min")
    print(f"  Final flow: {meas[-1]:.3f} L/min")
    print(f"  Final error: {err[-1]:.3f} L/min")
    print(f"  Final control: {u_ctrl[-1]:.3f}")

    try:
        import matplotlib.pyplot as plt
        fig, axes = plt.subplots(3, 1, figsize=(10, 8), sharex=True)
        axes[0].plot(steps, sp, 'r--', label='Setpoint')
        axes[0].plot(steps, meas, 'b-', label='Measured')
        axes[0].set_ylabel('Flow [L/min]')
        axes[0].legend()
        axes[0].set_title(f'FOPID SOS Step Response (λ={lambda_val}, μ={mu_val})')
        axes[0].grid(True, alpha=0.3)
        axes[1].plot(steps, err, 'g-', label='Error')
        axes[1].set_ylabel('Error [L/min]')
        axes[1].legend()
        axes[1].grid(True, alpha=0.3)
        axes[2].plot(steps, u_ctrl, 'm-', label='Control u')
        axes[2].set_ylabel('Control Output')
        axes[2].set_xlabel('Step [n]')
        axes[2].legend()
        axes[2].grid(True, alpha=0.3)
        plt.tight_layout()
        plt.savefig('fopid_sos_step_response.png', dpi=150)
        print("[OK] Plot -> fopid_sos_step_response.png")
    except ImportError:
        print("[WARN] matplotlib not available, skipping plot")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(
        description='FOPID Golden Model — Oustaloup + Tustin SOS + Q8.16 coefficients'
    )
    parser.add_argument('--generate-coeffs', action='store_true',
                        help='Print SV ROM code, save to fopid_coefficients.sv')
    parser.add_argument('--simulate', action='store_true',
                        help='Run 1000-step sim with plot')
    parser.add_argument('--compare', type=str, metavar='FILE',
                        help='Compare RTL output CSV with golden model')
    parser.add_argument('--lambda', type=float, default=0.7, dest='lambda_val',
                        help='Fractional integrator order (default: 0.7)')
    parser.add_argument('--mu', type=float, default=0.4,
                        help='Fractional differentiator order (default: 0.4)')
    parser.add_argument('--Kp', type=float, default=1.5)
    parser.add_argument('--Ki', type=float, default=0.8)
    parser.add_argument('--Kd', type=float, default=0.3)
    parser.add_argument('--Ts', type=float, default=0.01,
                        help='Sampling time in seconds (default: 0.01)')
    parser.add_argument('--steps', type=int, default=1000,
                        help='Number of simulation steps (default: 1000)')

    args = parser.parse_args()

    if not any([args.generate_coeffs, args.simulate, args.compare]):
        print_coefficients(args.lambda_val, args.mu, Ts=args.Ts)
        run_simulation(args.steps, args.Kp, args.Ki, args.Kd,
                       args.lambda_val, args.mu, args.Ts)
    else:
        if args.generate_coeffs:
            print_coefficients(args.lambda_val, args.mu, Ts=args.Ts)
        if args.simulate:
            run_simulation(args.steps, args.Kp, args.Ki, args.Kd,
                           args.lambda_val, args.mu, args.Ts)
        if args.compare:
            compare_rtl(args.compare, args.Kp, args.Ki, args.Kd,
                        args.lambda_val, args.mu, args.Ts)
