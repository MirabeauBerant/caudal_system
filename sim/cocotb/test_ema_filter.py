"""
test_ema_filter.py — cocotb testbench for ema_filter.sv

Proyecto : Caudalimetro Difuso Embebido en FPGA
Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz

Tests EMA filter: y[n] = y[n-1] + (x[n] - y[n-1]) >>> SHIFT_BITS
Accumulator runs at extended width (DATA_WIDTH + SHIFT_BITS).
Output = accum >>> SHIFT_BITS (arithmetic for signed, logical for unsigned).

Coverage:
  - reset behavior
  - unsigned step response (exponential approach)
  - signed step response (negative input)
  - convergence after many samples
  - noise rejection (smoother output)
  - valid gating (no update when valid=0)
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles, FallingEdge
import random
import math


# ── Constants matching RTL defaults ──
DATA_WIDTH = 16
SHIFT_BITS = 3
EXT_WIDTH = DATA_WIDTH + SHIFT_BITS  # 19 bits internal accumulator
MASK_EXT = (1 << EXT_WIDTH) - 1
MASK_DATA = (1 << DATA_WIDTH) - 1


def to_twos_comp(val, bits):
    """convert signed integer to two's complement unsigned"""
    if val < 0:
        return val + (1 << bits)
    return val & ((1 << bits) - 1)


def from_twos_comp(val, bits):
    """convert two's complement unsigned to signed integer"""
    val = val & ((1 << bits) - 1)
    if val >= (1 << (bits - 1)):
        return val - (1 << bits)
    return val


def ema_model_signed(samples, shift_bits=SHIFT_BITS):
    """
    Python reference model — signed mode.
    Matches RTL: extended accumulator, arithmetic shift.
    accum starts at 0, width = DATA_WIDTH + SHIFT_BITS.
    """
    ext_w = DATA_WIDTH + shift_bits
    accum = 0  # signed, (ext_w)-bit
    outputs = []
    for x in samples:
        # input extended: sign-extend then shift left
        inp_ext = x << shift_bits  # arithmetic, keep sign
        diff = inp_ext - accum
        # arithmetic right shift (Python // works for negative)
        delta = diff >> shift_bits
        accum = accum + delta
        # clamp to ext_w bits signed
        lo = -(1 << (ext_w - 1))
        hi = (1 << (ext_w - 1)) - 1
        accum = max(lo, min(hi, accum))
        # output = accum >>> shift_bits (arithmetic)
        out = accum >> shift_bits
        # clamp to DATA_WIDTH signed
        lo_d = -(1 << (DATA_WIDTH - 1))
        hi_d = (1 << (DATA_WIDTH - 1)) - 1
        out = max(lo_d, min(hi_d, out))
        outputs.append(out)
    return outputs


def ema_model_unsigned(samples, shift_bits=SHIFT_BITS):
    """
    Python reference model — unsigned mode.
    RTL uses signed accumulator internally but zero-extends input.
    """
    ext_w = DATA_WIDTH + shift_bits
    accum = 0
    outputs = []
    for x in samples:
        # input: zero-extend then shift left
        inp_ext = x << shift_bits
        diff = inp_ext - accum
        # arithmetic right shift (diff can be negative internally)
        delta = diff >> shift_bits
        accum = accum + delta
        # output = accum >> shift_bits (logical shift for unsigned)
        out = accum >> shift_bits
        out = out & MASK_DATA
        outputs.append(out)
    return outputs


async def do_reset(dut):
    """assert reset low for 5 cycles, then release"""
    dut.i_rst_n.value = 0
    dut.i_valid.value = 0
    dut.i_data.value = 0
    await ClockCycles(dut.i_clk, 5)
    dut.i_rst_n.value = 1
    await RisingEdge(dut.i_clk)


async def apply_sample(dut, value, is_signed=True):
    """drive one sample with valid strobe, wait for output"""
    if is_signed:
        dut.i_data.value = to_twos_comp(value, DATA_WIDTH)
    else:
        dut.i_data.value = value & MASK_DATA
    dut.i_valid.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_valid.value = 0
    await RisingEdge(dut.i_clk)  # output registered 1 cycle later


# ═════════════════════════════════════════════════════════════════════
#  TEST 1: Reset — all outputs zero after reset
# ═════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_reset(dut):
    """verify all outputs zeroed after reset"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    await do_reset(dut)

    filtered = int(dut.o_filtered.value)
    valid = int(dut.o_valid.value)
    assert filtered == 0, f"RESET FAIL: o_filtered={filtered}, expected 0"
    assert valid == 0, f"RESET FAIL: o_valid={valid}, expected 0"
    dut._log.info("PASS: reset clears all outputs")


# ═════════════════════════════════════════════════════════════════════
#  TEST 2: Step response — unsigned mode exponential approach
# ═════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_step_response(dut):
    """apply constant step input=1000 (unsigned), check exponential approach"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    await do_reset(dut)

    step_val = 1000
    num_samples = 30
    prev_out = 0

    for i in range(num_samples):
        # drive unsigned value directly (SIGNED_DATA=1 is default but
        # 1000 fits in positive range of signed 16-bit)
        dut.i_data.value = step_val
        dut.i_valid.value = 1
        await RisingEdge(dut.i_clk)
        dut.i_valid.value = 0
        await RisingEdge(dut.i_clk)

        out = int(dut.o_filtered.value)
        if i > 0:
            # output must be monotonically increasing toward step_val
            assert out >= prev_out, (
                f"STEP FAIL @ sample {i}: out={out} < prev={prev_out}"
            )
        prev_out = out

    # after 30 samples with alpha=1/8, should be close to 1000
    # (1 - (7/8)^30) * 1000 ≈ 983
    assert prev_out > 900, (
        f"STEP FAIL: final output={prev_out}, expected >900"
    )
    dut._log.info(f"PASS: step response final={prev_out} (target=1000)")


# ═════════════════════════════════════════════════════════════════════
#  TEST 3: Signed step response — negative input
# ═════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_signed_step_response(dut):
    """apply negative step input=-500, check approach from below"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    await do_reset(dut)

    step_val = -500
    num_samples = 40
    prev_out = 0

    for i in range(num_samples):
        dut.i_data.value = to_twos_comp(step_val, DATA_WIDTH)
        dut.i_valid.value = 1
        await RisingEdge(dut.i_clk)
        dut.i_valid.value = 0
        await RisingEdge(dut.i_clk)

        raw = int(dut.o_filtered.value)
        out = from_twos_comp(raw, DATA_WIDTH)
        if i > 0:
            # output must be monotonically decreasing (toward -500)
            assert out <= prev_out, (
                f"SIGNED STEP FAIL @ sample {i}: out={out} > prev={prev_out}"
            )
        prev_out = out

    # after 40 samples: (1-(7/8)^40)*(-500) ≈ -497
    assert prev_out < -400, (
        f"SIGNED STEP FAIL: final={prev_out}, expected < -400"
    )
    dut._log.info(f"PASS: signed step response final={prev_out} (target=-500)")


# ═════════════════════════════════════════════════════════════════════
#  TEST 4: Convergence — 100 samples of same value
# ═════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_convergence(dut):
    """100 samples of same value, output must converge within ±1"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    await do_reset(dut)

    target = 2048
    for i in range(100):
        dut.i_data.value = target
        dut.i_valid.value = 1
        await RisingEdge(dut.i_clk)
        dut.i_valid.value = 0
        await RisingEdge(dut.i_clk)

    final = int(dut.o_filtered.value)
    diff = abs(final - target)
    assert diff <= 1, (
        f"CONVERGE FAIL: final={final}, target={target}, diff={diff}"
    )
    dut._log.info(f"PASS: converged to {final} (target={target}, diff={diff})")


# ═════════════════════════════════════════════════════════════════════
#  TEST 5: Noise rejection — output smoother than input
# ═════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_noise_rejection(dut):
    """apply step+noise, verify output variance < input variance"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    await do_reset(dut)

    random.seed(42)
    base = 1500
    noise_amp = 200
    num_samples = 80
    inputs = []
    outputs = []

    # settle filter first with 20 clean samples
    for _ in range(20):
        dut.i_data.value = base
        dut.i_valid.value = 1
        await RisingEdge(dut.i_clk)
        dut.i_valid.value = 0
        await RisingEdge(dut.i_clk)

    # now apply noisy signal
    for _ in range(num_samples):
        noisy = base + random.randint(-noise_amp, noise_amp)
        noisy = max(0, min(MASK_DATA, noisy))
        inputs.append(noisy)

        dut.i_data.value = noisy
        dut.i_valid.value = 1
        await RisingEdge(dut.i_clk)
        dut.i_valid.value = 0
        await RisingEdge(dut.i_clk)

        out = int(dut.o_filtered.value)
        outputs.append(out)

    # compute variance
    in_mean = sum(inputs) / len(inputs)
    out_mean = sum(outputs) / len(outputs)
    in_var = sum((x - in_mean) ** 2 for x in inputs) / len(inputs)
    out_var = sum((x - out_mean) ** 2 for x in outputs) / len(outputs)

    assert out_var < in_var, (
        f"NOISE FAIL: output variance {out_var:.1f} >= input variance {in_var:.1f}"
    )
    reduction = (1.0 - out_var / in_var) * 100
    dut._log.info(
        f"PASS: noise rejection {reduction:.1f}% "
        f"(in_var={in_var:.1f}, out_var={out_var:.1f})"
    )


# ═════════════════════════════════════════════════════════════════════
#  TEST 6: Valid gating — no update when valid=0
# ═════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_valid_gating(dut):
    """verify filter does NOT update accumulator when i_valid=0"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    await do_reset(dut)

    # load some initial value
    for _ in range(10):
        dut.i_data.value = 500
        dut.i_valid.value = 1
        await RisingEdge(dut.i_clk)
        dut.i_valid.value = 0
        await RisingEdge(dut.i_clk)

    snapshot = int(dut.o_filtered.value)
    assert snapshot > 0, "GATING SETUP FAIL: filter not primed"

    # now drive different data WITHOUT valid — output must NOT change
    for _ in range(20):
        dut.i_data.value = 30000
        dut.i_valid.value = 0
        await RisingEdge(dut.i_clk)

    after = int(dut.o_filtered.value)
    assert after == snapshot, (
        f"GATING FAIL: output changed {snapshot} → {after} without valid"
    )
    dut._log.info(f"PASS: valid gating holds output at {snapshot}")
