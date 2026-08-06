import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer
@cocotb.test()
async def test_z(dut):
    cocotb.start_soon(Clock(dut.i_clk_50mhz, 20, units='ns').start())
    dut.i_rst_n.value = 0
    await ClockCycles(dut.i_clk_50mhz, 10)
    dut.i_rst_n.value = 1
    await ClockCycles(dut.i_clk_50mhz, 10)
    
    val1 = dut.o_obs_adc_raw.value.binstr
    dut._log.info(f'RAW AFTER RESET: {val1}')
    
    val2 = dut.w_adc_raw.value.binstr
    dut._log.info(f'W_ADC_RAW AFTER RESET: {val2}')
