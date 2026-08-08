import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles, Edge, Timer

async def i2c_slave(dut):
    # Mock I2C slave for ADS1115
    while True:
        await RisingEdge(dut.io_adc_scl)
        # Just don't do anything complex, we just need it to not pull down forever
        pass

@cocotb.test()
async def test_i2c_adc(dut):
    clock = Clock(dut.i_clk_50mhz, 20, units="ns")  # 50 MHz
    cocotb.start_soon(clock.start())
    
    # We must not drive SDA/SCL continuously, only pull down or Z.
    # In Verilog they are inouts.
    # To mock pull-up, we don't drive them to 1 from the testbench unless we have to, 
    # but cocotb can just set them to 'Z' and Verilog pullup will work, or we just drive 1.
    dut.io_adc_sda.value = 1
    
    dut.i_rst_n.value = 0
    await ClockCycles(dut.i_clk_50mhz, 10)
    dut.i_rst_n.value = 1
    
    cocotb.start_soon(i2c_slave(dut))
    
    st_prev = 0
    for _ in range(50000): # Allow more cycles
        await RisingEdge(dut.i_clk_50mhz)
        current_st = dut.u_ads1115.r_st.value
        if current_st != st_prev:
            dut._log.info(f"ads1115_ctrl state changed to {current_st}")
            st_prev = current_st
            
        if dut.u_ads1115.o_valid.value == 1:
            dut._log.info(f"ADC valid pulse! RAW: {dut.u_ads1115.o_adc_raw.value}")
            break
            
    await Timer(10, units="us")
