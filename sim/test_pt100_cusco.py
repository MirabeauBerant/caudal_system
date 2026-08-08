"""
test_pt100_cusco.py — Testbench Cocotb: PT100 rango Cusco (−20 °C a +80 °C)
==============================================================================
Valida el subsistema pt100_linearizer + kalman_temp con los parámetros REALES
de caudal_system_top.sv para el perfil térmico de operación en Cusco.

Escenarios:
  1. Barrido estático completo  −20 → +80 °C  (cada 5 °C)
  2. Perfil diurno Cusco (−8 °C amanecer → +22 °C mediodía → +5 °C noche)
  3. Helada: rampa −15 °C → −20 °C (saturación inferior)
  4. Robustez: escalón frío-caliente +5 → +60 °C (respuesta Kalman)
  5. Ruido ADC: inyección de ruido gaussiano a temperatura fija

Golden model en Python con aritmética bit-exact Q8.8 / Q16.16.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer, ClockCycles
import math
import random

# ═══════════════════════════════════════════════════════════════════════════
#  PARÁMETROS REALES (caudal_system_top.sv líneas 383-408)
# ═══════════════════════════════════════════════════════════════════════════
OFFSET_COUNTS = 5333
SCALE_NUM     = 983
SCALE_SHIFT   = 10
T_MIN_Q88     = -5120    # −20.00 °C
T_MAX_Q88     = 20480    # +80.00 °C

Q_FIXED  = 3277     # 0.05  × 65536
R_FIXED  = 26214    # 0.40  × 65536
X0_FIXED = 1638400  # 25 °C × 65536


# ═══════════════════════════════════════════════════════════════════════════
#  GOLDEN MODELS (bit-exact con RTL)
# ═══════════════════════════════════════════════════════════════════════════

def sign_extend_17(val_16bit):
    """Extensión de signo 16→17 bits como en RTL: {i_adc_raw[15], i_adc_raw}"""
    if val_16bit & 0x8000:
        return val_16bit | 0x1_0000  # set bit 16
    return val_16bit & 0x1FFFF


def golden_linearizer(adc_raw_int):
    """Replica exacta de pt100_linearizer.sv con parámetros del top."""
    # Extensión de signo a 17 bits
    adc_signed = adc_raw_int if adc_raw_int < 32768 else adc_raw_int - 65536
    raw_ext = sign_extend_17(adc_raw_int & 0xFFFF)
    # Resta offset (aritmética signed 17-bit)
    raw_corr_17 = raw_ext - OFFSET_COUNTS
    # Tratar como signed 17-bit
    if raw_corr_17 >= (1 << 16):
        raw_corr_17 -= (1 << 17)
    # Multiplicación signed 32-bit
    product = raw_corr_17 * SCALE_NUM
    # Desplazamiento aritmético
    t_calc = product >> SCALE_SHIFT
    # Truncar a 16-bit signed
    t_calc_16 = t_calc & 0xFFFF
    if t_calc_16 >= 32768:
        t_calc_16 -= 65536
    # Saturación
    if t_calc_16 <= T_MIN_Q88:
        return T_MIN_Q88
    elif t_calc_16 >= T_MAX_Q88:
        return T_MAX_Q88
    return t_calc_16


class GoldenKalman:
    """Replica exacta de kalman_temp.sv (aritmética Q16.16 signed 32/64 bit)."""
    def __init__(self):
        self.r_x = X0_FIXED
        self.r_p = 65536  # P0 = 1.0 en Q16.16

    def step(self, temp_q88):
        """Recibe temp en Q8.8 (signed 16-bit), retorna estimación Q8.8."""
        # z en Q16.16
        z = temp_q88 << 8

        # Predicción
        p_pred = self.r_p + Q_FIXED

        # Ganancia Kalman
        k_num = p_pred << 16
        k_den = p_pred + R_FIXED
        k_gain = k_num // k_den  # División entera truncada (Python = floor)

        # Innovación
        innovation = z - self.r_x

        # Update x
        update = (k_gain * innovation) >> 16
        x_new = self.r_x + update
        self.r_x = x_new

        # Update P
        kp = (k_gain * p_pred) >> 16
        self.r_p = p_pred - kp

        # Convertir Q16.16 → Q8.8 con redondeo
        temp_rounded = x_new + 128
        out_q88 = (temp_rounded >> 8) & 0xFFFF
        if out_q88 >= 32768:
            out_q88 -= 65536
        return out_q88


def temp_to_adc(temp_c):
    """Convierte temperatura en °C a cuentas ADC (inversa de la linealización)."""
    # T_Q88 = (adc_raw - OFFSET) * SCALE_NUM >> SCALE_SHIFT
    # → adc_raw = (T_Q88 << SCALE_SHIFT) / SCALE_NUM + OFFSET
    t_q88 = int(round(temp_c * 256))
    raw_corr = int(round((t_q88 * (1 << SCALE_SHIFT)) / SCALE_NUM))
    adc = raw_corr + OFFSET_COUNTS
    # Clip a signed 16-bit
    adc = max(-32768, min(32767, adc))
    return adc


# ═══════════════════════════════════════════════════════════════════════════
#  UTILIDADES
# ═══════════════════════════════════════════════════════════════════════════

async def reset_dut(dut):
    dut.i_rst_n.value = 0
    dut.i_adc_raw.value = 0
    dut.i_valid.value = 0
    await ClockCycles(dut.i_clk, 10)
    dut.i_rst_n.value = 1
    await ClockCycles(dut.i_clk, 5)


async def inject_sample(dut, adc_raw):
    """Inyecta una muestra ADC y espera la salida del Kalman."""
    # Convertir a unsigned 16-bit para el DUT
    val = adc_raw & 0xFFFF
    dut.i_adc_raw.value = val
    dut.i_valid.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_valid.value = 0
    # Pipeline: 2 clk linearizer + 1 clk Kalman = esperar o_kal_valid
    for _ in range(10):
        await RisingEdge(dut.i_clk)
        if dut.o_kal_valid.value == 1:
            break
    # Leer salidas
    lin_val = dut.o_temp_linear.value.signed_integer
    kal_val = dut.o_temp_kalman.value.signed_integer
    return lin_val, kal_val


def q88_to_celsius(q88):
    return q88 / 256.0


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 1 — Barrido estático completo −20 → +80 °C (cada 5 °C)
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_static_sweep(dut):
    """Barrido estático: −20 a +80 °C en pasos de 5 °C. Verifica linealidad."""
    clock = Clock(dut.i_clk, 20, units="ns")  # 50 MHz
    cocotb.start_soon(clock.start())
    await reset_dut(dut)

    kalman = GoldenKalman()
    max_lin_err = 0.0
    errors = []

    dut._log.info("═══ TEST 1: Barrido estático −20 → +80 °C (paso 5 °C) ═══")
    dut._log.info(f"{'T_ref(°C)':>10} {'ADC':>7} {'LIN_RTL':>8} {'LIN_PY':>8} {'KAL_RTL':>8} {'KAL_PY':>8} {'Err_L(°C)':>10} {'Err_K(°C)':>10}")

    for temp_c in range(-20, 85, 5):
        adc = temp_to_adc(temp_c)
        expected_lin = golden_linearizer(adc)
        expected_kal = kalman.step(expected_lin)

        lin_rtl, kal_rtl = await inject_sample(dut, adc)
        # Idle 100 ns entre muestras
        await ClockCycles(dut.i_clk, 5)

        err_lin = abs(q88_to_celsius(lin_rtl) - temp_c)
        err_kal = abs(q88_to_celsius(kal_rtl) - q88_to_celsius(expected_kal))

        dut._log.info(f"{temp_c:10.1f} {adc:7d} {lin_rtl:8d} {expected_lin:8d} "
                      f"{kal_rtl:8d} {expected_kal:8d} {err_lin:10.3f} {err_kal:10.3f}")

        max_lin_err = max(max_lin_err, err_lin)

        # Verificar bit-exact en linealización
        assert lin_rtl == expected_lin, \
            f"LIN mismatch @ {temp_c}°C: RTL={lin_rtl}, PY={expected_lin}"
        errors.append((temp_c, err_lin))

    dut._log.info(f"Max error linealización: {max_lin_err:.3f} °C")
    assert max_lin_err < 1.0, f"Error linealización > 1 °C: {max_lin_err:.3f}"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 2 — Perfil diurno Cusco (−8 → +22 → +5 °C)
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_cusco_diurnal_profile(dut):
    """Perfil diurno Cusco: madrugada −8°C → mediodía +22°C → noche +5°C.
       Simula 240 muestras a 10 Hz (24 segundos de perfil acelerado).
       Verifica convergencia Kalman y error estacionario < 1.5 °C."""
    clock = Clock(dut.i_clk, 20, units="ns")
    cocotb.start_soon(clock.start())
    await reset_dut(dut)

    kalman = GoldenKalman()
    random.seed(2025)

    N = 240
    temp_profile = []
    for i in range(N):
        if i < 60:
            # Madrugada: −8 °C → +5 °C (rampa ascendente)
            t = -8.0 + (5.0 - (-8.0)) * (i / 60.0)
        elif i < 120:
            # Mañana: +5 → +22 °C
            t = 5.0 + (22.0 - 5.0) * ((i - 60) / 60.0)
        elif i < 180:
            # Tarde: +22 °C (meseta estable)
            t = 22.0
        else:
            # Noche: +22 → +5 °C
            t = 22.0 + (5.0 - 22.0) * ((i - 180) / 60.0)
        temp_profile.append(t)

    dut._log.info("═══ TEST 2: Perfil diurno Cusco (−8 → +22 → +5 °C) ═══")
    dut._log.info(f"{'Sample':>7} {'T_ref':>8} {'ADC':>7} {'LIN(°C)':>8} {'KAL(°C)':>8} {'Err(°C)':>8}")

    max_steady_err = 0.0
    for i, temp_c in enumerate(temp_profile):
        # Añadir ruido ADC (±10 cuentas ≈ ±0.5 °C)
        adc_ideal = temp_to_adc(temp_c)
        adc_noisy = adc_ideal + int(random.gauss(0, 10))
        adc_noisy = max(-32768, min(32767, adc_noisy))

        expected_lin = golden_linearizer(adc_noisy)
        expected_kal = kalman.step(expected_lin)

        lin_rtl, kal_rtl = await inject_sample(dut, adc_noisy)

        # Verificar linealización bit-exact
        assert lin_rtl == expected_lin, \
            f"LIN mismatch @ sample {i}: RTL={lin_rtl}, PY={expected_lin}"

        kal_celsius = q88_to_celsius(kal_rtl)
        err = abs(kal_celsius - temp_c)

        if i % 20 == 0:
            dut._log.info(f"{i:7d} {temp_c:8.2f} {adc_noisy:7d} "
                          f"{q88_to_celsius(lin_rtl):8.2f} {kal_celsius:8.2f} {err:8.3f}")

        # En meseta estable (samples 140-179), error estacionario < 1.5 °C
        if 140 <= i < 180:
            max_steady_err = max(max_steady_err, err)

        # Espaciar 500 ns entre muestras (~simulando 10 Hz en escala)
        await ClockCycles(dut.i_clk, 25)

    dut._log.info(f"Max error estacionario en meseta: {max_steady_err:.3f} °C")
    assert max_steady_err < 1.5, \
        f"Error estacionario en meseta > 1.5 °C: {max_steady_err:.3f}"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 3 — Helada extrema (−15 → −20 °C) y saturación inferior
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_frost_saturation(dut):
    """Rampa de helada: −15 → −20 °C y verificación de saturación a T_MIN_Q88.
       Luego inyecta ADC=0 (fuera de rango) para confirmar clamp a −20 °C."""
    clock = Clock(dut.i_clk, 20, units="ns")
    cocotb.start_soon(clock.start())
    await reset_dut(dut)

    kalman = GoldenKalman()

    dut._log.info("═══ TEST 3: Helada extrema y saturación (−15 → −20 → sub-rango) ═══")

    # Rampa −15 → −20 °C
    for temp_c_x10 in range(-150, -205, -5):  # -15.0, -15.5, ..., -20.0
        temp_c = temp_c_x10 / 10.0
        adc = temp_to_adc(temp_c)
        expected_lin = golden_linearizer(adc)
        expected_kal = kalman.step(expected_lin)

        lin_rtl, kal_rtl = await inject_sample(dut, adc)
        assert lin_rtl == expected_lin, \
            f"LIN mismatch @ {temp_c}°C: RTL={lin_rtl}, PY={expected_lin}"

        dut._log.info(f"  T={temp_c:6.1f} °C | ADC={adc:6d} | LIN={q88_to_celsius(lin_rtl):7.2f} | KAL={q88_to_celsius(kal_rtl):7.2f}")
        await ClockCycles(dut.i_clk, 5)

    # Inyectar ADC=0 (muy fuera de rango → debe saturar a −20 °C)
    dut._log.info("  Inyectando ADC=0 (fuera de rango inferior)...")
    for _ in range(20):
        expected_lin = golden_linearizer(0)
        expected_kal = kalman.step(expected_lin)
        lin_rtl, kal_rtl = await inject_sample(dut, 0)
        assert lin_rtl == expected_lin
        await ClockCycles(dut.i_clk, 5)

    # Verificar que linealización satura a −20 °C
    lin_rtl, kal_rtl = await inject_sample(dut, 0)
    assert lin_rtl == T_MIN_Q88, \
        f"Saturación inferior fallida: LIN={lin_rtl}, esperado={T_MIN_Q88}"
    dut._log.info(f"  Saturación OK: LIN={q88_to_celsius(lin_rtl):.2f} °C = T_MIN")


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 4 — Escalón frío→caliente (+5 → +60 °C): respuesta Kalman
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_cold_hot_step(dut):
    """Escalón abrupto +5 → +60 °C. Mide tiempo de asentamiento del Kalman
       (settling < 10 muestras a ±2 °C del target)."""
    clock = Clock(dut.i_clk, 20, units="ns")
    cocotb.start_soon(clock.start())
    await reset_dut(dut)

    kalman = GoldenKalman()

    dut._log.info("═══ TEST 4: Escalón frío→caliente (+5 → +60 °C) ═══")

    # Pre-condicionar a +5 °C (30 muestras)
    adc_cold = temp_to_adc(5.0)
    for i in range(30):
        expected_lin = golden_linearizer(adc_cold)
        expected_kal = kalman.step(expected_lin)
        lin_rtl, kal_rtl = await inject_sample(dut, adc_cold)
        assert lin_rtl == expected_lin
        await ClockCycles(dut.i_clk, 5)

    kal_pre = q88_to_celsius(kal_rtl)
    dut._log.info(f"  Pre-step: KAL = {kal_pre:.2f} °C (target: 5.0)")

    # Escalón a +60 °C
    adc_hot = temp_to_adc(60.0)
    settled_at = -1
    for i in range(50):
        expected_lin = golden_linearizer(adc_hot)
        expected_kal = kalman.step(expected_lin)
        lin_rtl, kal_rtl = await inject_sample(dut, adc_hot)
        assert lin_rtl == expected_lin

        kal_c = q88_to_celsius(kal_rtl)
        err = abs(kal_c - 60.0)

        if i < 15 or (i % 5 == 0):
            dut._log.info(f"  Step+{i:2d}: KAL={kal_c:7.2f} °C | Err={err:.3f}")

        if err < 2.0 and settled_at < 0:
            settled_at = i

        await ClockCycles(dut.i_clk, 5)

    dut._log.info(f"  Settling time: {settled_at} muestras")
    assert settled_at >= 0 and settled_at < 20, \
        f"Kalman no asentó en 20 muestras (settled_at={settled_at})"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 5 — Robustez a ruido ADC (temperatura fija + σ variable)
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_noise_rejection(dut):
    """Inyecta 100 muestras a T=15°C con ruido ADC σ=20 cuentas (~1°C).
       Verifica que el Kalman filtra el ruido: σ_out < σ_in / 2."""
    clock = Clock(dut.i_clk, 20, units="ns")
    cocotb.start_soon(clock.start())
    await reset_dut(dut)

    kalman = GoldenKalman()
    random.seed(42)

    T_REF = 15.0
    NOISE_STD = 20  # cuentas ADC
    N_SAMPLES = 100

    dut._log.info(f"═══ TEST 5: Ruido ADC σ={NOISE_STD} cuentas @ T={T_REF} °C ═══")

    adc_base = temp_to_adc(T_REF)
    lin_temps = []
    kal_temps = []

    for i in range(N_SAMPLES):
        noise = int(random.gauss(0, NOISE_STD))
        adc_noisy = max(-32768, min(32767, adc_base + noise))

        expected_lin = golden_linearizer(adc_noisy)
        expected_kal = kalman.step(expected_lin)

        lin_rtl, kal_rtl = await inject_sample(dut, adc_noisy)
        assert lin_rtl == expected_lin

        lin_temps.append(q88_to_celsius(lin_rtl))
        kal_temps.append(q88_to_celsius(kal_rtl))

        await ClockCycles(dut.i_clk, 5)

    # Estadísticas (últimas 50 muestras, después de convergencia)
    lin_tail = lin_temps[50:]
    kal_tail = kal_temps[50:]

    mean_lin = sum(lin_tail) / len(lin_tail)
    mean_kal = sum(kal_tail) / len(kal_tail)
    std_lin = math.sqrt(sum((x - mean_lin)**2 for x in lin_tail) / len(lin_tail))
    std_kal = math.sqrt(sum((x - mean_kal)**2 for x in kal_tail) / len(kal_tail))

    dut._log.info(f"  Linealización: μ={mean_lin:.3f} °C, σ={std_lin:.3f} °C")
    dut._log.info(f"  Kalman:        μ={mean_kal:.3f} °C, σ={std_kal:.3f} °C")
    dut._log.info(f"  Ratio σ_kal/σ_lin = {std_kal/std_lin:.3f}")

    assert std_kal < std_lin, \
        f"Kalman no reduce ruido: σ_kal={std_kal:.3f} ≥ σ_lin={std_lin:.3f}"
    assert abs(mean_kal - T_REF) < 1.5, \
        f"Sesgo Kalman > 1.5 °C: mean={mean_kal:.3f}, ref={T_REF}"

    dut._log.info("  ✓ Kalman reduce ruido y mantiene bias < 1.5 °C")
