#=============================================================================
# test_sw_display_diff.py — Verificación de Mux de Display entre Modos
#=============================================================================
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge

CLK_PERIOD_NS = 20

@cocotb.test()
async def test_sw_display_modes(dut):
    """Verifica que i_sw=4'b1111 (OFF OFF) selecciona Caudal (0000) en caudal_system_top."""
    log = dut._log
    log.info("=" * 70)
    log.info("  VERIFICACION DE SWITCHES: caudal_system_top vs temp_only_top")
    log.info("=" * 70)

    cocotb.start_soon(Clock(dut.i_clk_50mhz, CLK_PERIOD_NS, unit="ns").start())
    dut.i_rst_n.value = 0
    dut.i_sensor.value = 0
    dut.i_sw.value = 0b1111  # Todos los switches OFF (pull-up por defecto al encender)
    await Timer(100, unit="ns")
    dut.i_rst_n.value = 1
    await Timer(100, unit="ns")

    # Forzar un valor simulado de ADC RAW y Temp Kalman para probar la selección
    dut.u_top.w_adc_raw.value = 12345
    dut.u_top.w_temp_kalman.value = 6400  # 25.0 °C Q8.8
    await Timer(100, unit="ns")

    # 1. Caso i_sw = 4'b1111 (Todos OFF)
    # En caudal_system_top: w_sw_pos = ~4'b1111 = 4'b0000 -> w_sw_pos[1:0] = 2'b00 (Caudal)
    disp_00 = int(dut.u_top.w_display_val.value)
    kal_val = int(dut.u_top.w_temp_kalman.value)
    log.info(f"1. Switches OFF (i_sw=4'b1111) -> w_sw_pos[1:0]=2'b00 [DEFAULT]: "
             f"w_display_val={disp_00} (Temp Kalman={kal_val})")
    assert disp_00 == kal_val, "Modo 00 (Default) debe mostrar Temperatura Kalman"

    # 2. Caso i_sw = 4'b1100 (SW2=ON, SW1=ON en 0)
    # En caudal_system_top: w_sw_pos = ~4'b1100 = 4'b0011 -> w_sw_pos[1:0] = 2'b11 (RAW ADC)
    dut.i_sw.value = 0b1100
    await Timer(100, unit="ns")
    disp_11 = int(dut.u_top.w_display_val.value)
    adc_val = int(dut.u_top.w_adc_raw.value)
    log.info(f"2. SW1=ON, SW2=ON (i_sw=4'b1100) -> w_sw_pos[1:0]=2'b11: "
             f"w_display_val={disp_11} (ADC RAW={adc_val})")
    assert disp_11 == adc_val, "Modo 11 debe mostrar ADC RAW"

    # 3. Caso i_sw = 4'b1110 (SW1=ON, SW2=OFF)
    # En caudal_system_top: w_sw_pos = ~4'b1110 = 4'b0001 -> w_sw_pos[1:0] = 2'b01 (Caudal Calibrado)
    dut.i_sw.value = 0b1110
    await Timer(100, unit="ns")
    disp_01 = int(dut.u_top.w_display_val.value)
    flow_val = int(dut.u_top.w_flow_cal.value)
    log.info(f"3. SW1=ON, SW2=OFF (i_sw=4'b1110) -> w_sw_pos[1:0]=2'b01: "
             f"w_display_val={disp_01} (Caudal={flow_val})")
    assert disp_01 == flow_val, "Modo 01 debe mostrar Caudal"

    log.info("=" * 70)
    log.info("  [PASS] VERIFICACION DE SELECCION DE SWITCHES COMPLETADA")
    log.info("=" * 70)
