import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

@cocotb.test()
async def test_pt100(dut):
    clock = Clock(dut.i_clk, 20, units="ns")  # 50 MHz
    cocotb.start_soon(clock.start())
    
    dut.i_rst_n.value = 0
    dut.i_adc_raw.value = 0
    dut.i_valid.value = 0
    
    await ClockCycles(dut.i_clk, 5)
    dut.i_rst_n.value = 1
    await RisingEdge(dut.i_clk)
    
    # Pruebas:
    # 1. ADC = 7360 (Debería dar 0 en Q8.8, porque el offset es 7360)
    # 2. ADC = 8693 (Debería dar 5.0 °C aprox)
    test_cases = [
        (5333, -7.6), # Viejo cero
        (7360, 0.0),
        (8693, 5.0),
        (10000, 9.9)
    ]
    
    for adc_val, expected_t in test_cases:
        dut.i_adc_raw.value = adc_val
        dut.i_valid.value = 1
        await RisingEdge(dut.i_clk)
        dut.i_valid.value = 0
        
        # Latencia de 2 ciclos
        await ClockCycles(dut.i_clk, 2)
        
        result_q88 = int(dut.o_temp_q88.value.signed_integer)
        temp_c = result_q88 / 256.0
        
        dut._log.info(f"ADC: {adc_val} -> Q8.8: {result_q88} -> Temp: {temp_c:.2f} °C (Expected ~ {expected_t} °C)")
