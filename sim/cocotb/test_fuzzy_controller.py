import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

@cocotb.test()
async def test_fuzzy_zero(dut):
    """Prueba error ZE (0), deriv ZERO (0) -> correccion 0"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    dut.i_rst_n.value = 0
    dut.i_valid.value = 0
    await ClockCycles(dut.i_clk, 2)
    dut.i_rst_n.value = 1
    
    dut.i_error.value = 0
    dut.i_deriv.value = 0
    dut.i_valid.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_valid.value = 0
    
    await ClockCycles(dut.i_clk, 4) # Latencia pipeline
    assert dut.o_valid.value == 1
    assert dut.o_correction.value.signed_integer == 0

@cocotb.test()
async def test_fuzzy_nb_neg(dut):
    """Prueba error NB (-80), deriv NEG (-32) -> correccion positiva (+50)"""
    cocotb.start_soon(Clock(dut.i_clk, 20, units="ns").start())
    dut.i_rst_n.value = 0
    await ClockCycles(dut.i_clk, 2)
    dut.i_rst_n.value = 1
    
    dut.i_error.value = (-80) & 0xFFFF
    dut.i_deriv.value = (-32) & 0xFFFF
    dut.i_valid.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_valid.value = 0
    
    await ClockCycles(dut.i_clk, 4)
    assert dut.o_correction.value.signed_integer > 0
