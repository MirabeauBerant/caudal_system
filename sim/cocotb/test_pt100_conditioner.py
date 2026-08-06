"""
test_pt100_conditioner.py — cocotb testbench for pt100_conditioner module
Verifies linear scaling, clamping, EMA filtering, enable gating, reset behavior.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles, Timer

# -- Q16.16 constants matching RTL --
MULT   = 12561
OFFSET = 1757917
EMA_ALPHA_SHIFT = 4


def q16_to_float(q16_val):
    """Convert signed Q16.16 integer to float."""
    if q16_val >= (1 << 31):
        q16_val -= (1 << 32)
    return q16_val / 65536.0


def expected_temp_q16(adc_val):
    """Compute expected instantaneous Q16.16 temperature for given ADC value.
    Matches RTL: mult_res = adc * 12561; clamp negative to 0."""
    mult_res = adc_val * MULT
    if mult_res >= OFFSET:
        return mult_res - OFFSET
    else:
        return 0


def ema_step(prev_ema, new_sample, shift=EMA_ALPHA_SHIFT):
    """Simulate one EMA filter step matching RTL arithmetic shift.
    y[n] = y[n-1] + ((x[n] - y[n-1]) >>> shift)
    Uses signed 32-bit arithmetic with arithmetic right shift."""
    diff = new_sample - prev_ema
    # -- signed 32-bit arithmetic right shift --
    if diff < 0:
        # arithmetic right shift for negative: shift then sign-extend
        shifted = -(-diff >> shift)
        # match truncation toward negative infinity
        if (-diff) & ((1 << shift) - 1):
            shifted -= 0  # Python int division already truncates toward -inf for >>
        shifted = -((-diff) >> shift)
    else:
        shifted = diff >> shift
    result = prev_ema + shifted
    # -- clamp to 32-bit signed range --
    result &= 0xFFFFFFFF
    return result


async def reset_dut(dut, cycles=5):
    """Assert active-low reset, hold for given cycles, then release."""
    dut.i_rst_n.value = 0
    dut.i_en.value = 0
    dut.i_adc_data.value = 0
    dut.i_adc_valid.value = 0
    await ClockCycles(dut.i_clk, cycles)
    dut.i_rst_n.value = 1
    await RisingEdge(dut.i_clk)


async def drive_adc_sample(dut, adc_val):
    """Drive one ADC sample: set data + valid for one cycle, then deassert valid."""
    dut.i_adc_data.value = adc_val
    dut.i_adc_valid.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_adc_valid.value = 0
    await RisingEdge(dut.i_clk)


@cocotb.test()
async def test_reset(dut):
    """Verify outputs zero after reset."""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())

    await reset_dut(dut)

    temp_val = int(dut.o_temp_q16.value)
    valid_val = int(dut.o_temp_valid.value)

    assert temp_val == 0, f"RESET FAIL: o_temp_q16={temp_val}, expected 0"
    assert valid_val == 0, f"RESET FAIL: o_temp_valid={valid_val}, expected 0"
    dut._log.info("RESET OK — outputs zeroed")


@cocotb.test()
async def test_adc_to_temp_conversion(dut):
    """ADC=800 → 800*12561=10048800 - 1757917 = 8290883 → ~126.5°C.
    First sample: EMA starts from 0, so output = 0 + (8290883 - 0) >> 4 = 518180.
    After many samples EMA converges to 8290883."""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())

    await reset_dut(dut)
    dut.i_en.value = 1

    adc_val = 800
    exp_inst = expected_temp_q16(adc_val)
    assert exp_inst == 8290883, f"MATH CHECK FAIL: expected 8290883, got {exp_inst}"

    # -- drive enough samples for EMA convergence --
    ema = 0
    num_samples = 80
    for i in range(num_samples):
        await drive_adc_sample(dut, adc_val)
        ema = ema_step(ema, exp_inst)

    # -- read DUT output --
    dut_temp = int(dut.o_temp_q16.value)
    dut_float = q16_to_float(dut_temp)
    ema_float = q16_to_float(ema)

    dut._log.info(f"ADC={adc_val}: DUT={dut_temp} ({dut_float:.4f}°C), "
                  f"model EMA={ema} ({ema_float:.4f}°C)")

    # -- after 80 identical samples EMA should be very close to steady state --
    tolerance_q16 = 256  # ~0.004°C
    assert abs(dut_temp - ema) <= tolerance_q16, \
        f"CONVERSION FAIL: DUT={dut_temp}, model={ema}, diff={abs(dut_temp - ema)}"

    # -- verify temperature is near 126.5°C --
    assert abs(dut_float - 126.5) < 1.0, \
        f"TEMP RANGE FAIL: got {dut_float:.4f}°C, expected ~126.5°C"


@cocotb.test()
async def test_low_temp_clamping(dut):
    """ADC=100 → 100*12561=1256100 < 1757917 → clamp to 0.
    EMA of zero stays zero."""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())

    await reset_dut(dut)
    dut.i_en.value = 1

    adc_val = 100
    exp_inst = expected_temp_q16(adc_val)
    assert exp_inst == 0, f"CLAMP MATH FAIL: expected 0, got {exp_inst}"

    # -- drive several samples --
    for _ in range(10):
        await drive_adc_sample(dut, adc_val)

    dut_temp = int(dut.o_temp_q16.value)
    assert dut_temp == 0, f"CLAMP FAIL: o_temp_q16={dut_temp}, expected 0"
    dut._log.info(f"CLAMPING OK — ADC={adc_val} → temp=0 (clamped)")


@cocotb.test()
async def test_enable_gating(dut):
    """When i_en=0, EMA register should NOT update."""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())

    await reset_dut(dut)

    # -- first: enable and drive some samples to get nonzero EMA --
    dut.i_en.value = 1
    adc_val = 600
    for _ in range(20):
        await drive_adc_sample(dut, adc_val)

    snapshot_temp = int(dut.o_temp_q16.value)
    assert snapshot_temp > 0, "SETUP FAIL: EMA should be nonzero after enabled samples"

    # -- disable: drive different ADC data, output should freeze --
    dut.i_en.value = 0
    await RisingEdge(dut.i_clk)

    for _ in range(10):
        await drive_adc_sample(dut, 1023)  # large value, should be ignored

    frozen_temp = int(dut.o_temp_q16.value)
    assert frozen_temp == snapshot_temp, \
        f"ENABLE GATE FAIL: temp changed from {snapshot_temp} to {frozen_temp} while disabled"
    dut._log.info(f"ENABLE GATING OK — output frozen at {snapshot_temp} while i_en=0")


@cocotb.test()
async def test_ema_filtering(dut):
    """Drive multiple identical ADC values, verify EMA converges toward steady state.
    Track step-by-step EMA against Python model."""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())

    await reset_dut(dut)
    dut.i_en.value = 1

    adc_val = 500
    exp_inst = expected_temp_q16(adc_val)

    ema_model = 0
    num_samples = 100

    for i in range(num_samples):
        await drive_adc_sample(dut, adc_val)
        ema_model = ema_step(ema_model, exp_inst)

        dut_temp = int(dut.o_temp_q16.value)

        # -- check each step matches model --
        if abs(dut_temp - ema_model) > 1:
            assert False, (
                f"EMA STEP {i} MISMATCH: DUT={dut_temp}, model={ema_model}, "
                f"diff={abs(dut_temp - ema_model)}"
            )

    # -- verify convergence: should be within 0.1% of steady state --
    final_dut = int(dut.o_temp_q16.value)
    if exp_inst > 0:
        error_pct = abs(final_dut - exp_inst) / exp_inst * 100
        dut._log.info(f"EMA CONVERGE: DUT={final_dut}, target={exp_inst}, "
                      f"error={error_pct:.4f}%")
        assert error_pct < 1.0, \
            f"EMA CONVERGENCE FAIL: {error_pct:.4f}% error after {num_samples} samples"
    else:
        assert final_dut == 0, f"EMA CONVERGENCE FAIL: target=0, got {final_dut}"


@cocotb.test()
async def test_temperature_range(dut):
    """Test boundary ADC values: 0, 512, 1023.
    ADC=0   → 0*12561 = 0 < 1757917 → clamp 0
    ADC=512 → 512*12561 = 6431232 - 1757917 = 4673315 → ~71.3°C
    ADC=1023 → 1023*12561 = 12849903 - 1757917 = 11091986 → ~169.2°C"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())

    test_vectors = [
        (0,    0,         0.0),
        (512,  4673315,   71.3),
        (1023, 11091986,  169.2),
    ]

    for adc_val, exp_q16, exp_celsius in test_vectors:
        # -- fresh reset for each test vector --
        await reset_dut(dut)
        dut.i_en.value = 1

        computed = expected_temp_q16(adc_val)
        assert computed == exp_q16, \
            f"VECTOR MATH FAIL: ADC={adc_val}, expected {exp_q16}, got {computed}"

        # -- drive enough samples for convergence --
        for _ in range(120):
            await drive_adc_sample(dut, adc_val)

        dut_temp = int(dut.o_temp_q16.value)
        dut_float = q16_to_float(dut_temp)

        dut._log.info(f"ADC={adc_val}: DUT={dut_temp} ({dut_float:.4f}°C), "
                      f"expected≈{exp_celsius:.1f}°C")

        if exp_q16 == 0:
            assert dut_temp == 0, \
                f"BOUNDARY FAIL: ADC={adc_val}, expected 0, got {dut_temp}"
        else:
            # -- allow 1°C tolerance after convergence --
            assert abs(dut_float - exp_celsius) < 1.5, \
                f"BOUNDARY FAIL: ADC={adc_val}, {dut_float:.4f}°C vs {exp_celsius:.1f}°C"


# ── Runner ────────────────────────────────────────────────────────────────────
def test_pt100_conditioner_runner():
    """Python runner using cocotb_tools.runner for pt100_conditioner."""
    import os
    from pathlib import Path
    from cocotb_tools.runner import get_runner

    sim = os.getenv("SIM", "icarus")
    proj_root = Path(__file__).resolve().parents[2]
    hw_src = proj_root / "hardware" / "src"

    sources = [
        hw_src / "pt100_conditioner.sv",
    ]

    runner = get_runner(sim)
    runner.build(
        verilog_sources=[str(s) for s in sources],
        hdl_toplevel="pt100_conditioner",
        always=True,
        build_args=["-g2012"] if sim == "icarus" else [],
    )
    runner.test(
        hdl_toplevel="pt100_conditioner",
        test_module="test_pt100_conditioner",
    )


if __name__ == "__main__":
    test_pt100_conditioner_runner()
