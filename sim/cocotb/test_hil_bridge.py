import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

async def generate_pulses(dut, freq_hz, duration_ms):
    period_ns = 1e9 / freq_hz
    end_time = cocotb.utils.get_sim_time('ns') + (duration_ms * 1e6)
    while cocotb.utils.get_sim_time('ns') < end_time:
        dut.i_sensor.value = 1
        await Timer(100, units='us')
        dut.i_sensor.value = 0
        await Timer(period_ns - 100000, units='ns')

@cocotb.test()
async def test_hil_sweep(dut):
    """Simulacion HIL: Respuesta a 5 L/min"""
    cocotb.start_soon(Clock(dut.i_clk_50mhz, 20, units="ns").start())
    dut.i_rst_n.value = 0
    dut.i_sw.value = 5 # Setpoint 5 L/min
    dut.i_sensor.value = 0
    await Timer(100, units="ns")
    dut.i_rst_n.value = 1
    
    # 5 L/min -> F = 7.5*5 - 3 = 34.5 Hz
    await generate_pulses(dut, 34.5, 2000) # 2 segundos
    
    # flow_cal es Q8.8 -> 5 * 256 = 1280
    flow_medido = dut.u_auto_cal.o_flow_cal.value.integer
    assert flow_medido > 1000, f"Flujo bajo: {flow_medido}"
