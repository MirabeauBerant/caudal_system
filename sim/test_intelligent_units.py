import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, FallingEdge
import logging
import random

CLK_PERIOD_NS = 20

async def reset_dut(dut):
    dut.rst_n.value = 0
    dut.ema_i_valid.value = 0
    dut.kal_i_valid.value = 0
    dut.fuzz_i_valid.value = 0
    await Timer(100, unit="ns")
    dut.rst_n.value = 1
    await Timer(100, unit="ns")

@cocotb.test()
async def test_ema_filter(dut):
    """Prueba unitaria: Filtro EMA (Suavizado de caudal)"""
    cocotb.start_soon(Clock(dut.clk, CLK_PERIOD_NS, unit="ns").start())
    await reset_dut(dut)
    dut._log.info("Iniciando test: EMA Filter")

    # Simularemos un escalón ruidoso
    target = 1000
    dut.ema_i_valid.value = 1
    
    for i in range(20):
        noise = random.randint(-50, 50)
        dut.ema_i_data.value = target + noise
        await RisingEdge(dut.clk)
        
    await RisingEdge(dut.clk)
    filtered = int(dut.ema_o_filtered.value)
    dut._log.info(f"Salida EMA (con target {target}): {filtered}")
    
    # Después de 20 muestras, el EMA debería estar cerca de 1000 a pesar del ruido
    assert 950 <= filtered <= 1050, f"Error: Filtro EMA falló en converger. Valor: {filtered}"
    dut.ema_i_valid.value = 0
    dut._log.info("[PASS] EMA Filter estable.")

@cocotb.test()
async def test_kalman_temp(dut):
    """Prueba unitaria: Filtro de Kalman (Temperatura)"""
    # Ya hay un reloj corriendo del test anterior, pero cocotb.test resetea el env.
    cocotb.start_soon(Clock(dut.clk, CLK_PERIOD_NS, unit="ns").start())
    await reset_dut(dut)
    dut._log.info("Iniciando test: Kalman Filter")

    # Temp inicial es 25.0 C (6400 en Q8.8). Inyectamos 26.0 C (6656 en Q8.8) con mucho ruido.
    target_q88 = 6656
    
    # Dale varias iteraciones para que converja
    for i in range(50):
        noise = random.randint(-200, 200) # Ruido inyectado en Q8.8
        dut.kal_i_temp_q88.value = target_q88 + noise
        dut.kal_i_valid.value = 1
        await RisingEdge(dut.clk)
        dut.kal_i_valid.value = 0
        await RisingEdge(dut.clk)
        
    filtered_temp = int(dut.kal_o_temp_filt.value)
    dut._log.info(f"Salida Kalman final: {filtered_temp} (Target: {target_q88})")
    
    assert 6500 <= filtered_temp <= 6800, f"Error: Kalman no convergió al objetivo. Valor: {filtered_temp}"
    dut._log.info("[PASS] Kalman Filter eliminó el ruido satisfactoriamente.")

@cocotb.test()
async def test_fuzzy_supervisor(dut):
    """Prueba unitaria: Controlador Difuso (Lógica Takagi-Sugeno)"""
    cocotb.start_soon(Clock(dut.clk, CLK_PERIOD_NS, unit="ns").start())
    await reset_dut(dut)
    dut._log.info("Iniciando test: Fuzzy Supervisor")

    # Caso 1: Error Positivo Grande, Derivada Cero (Requiere Kp fuerte)
    # Error de 10.0 L/min -> Q8.8 = 2560
    await RisingEdge(dut.clk)
    dut.fuzz_i_error.value = 2560
    dut.fuzz_i_deriv.value = 0
    dut.fuzz_i_valid.value = 1
    
    await RisingEdge(dut.clk)
    dut.fuzz_i_valid.value = 0
    
    # Esperamos a que o_valid suba
    timeout = 0
    valid_detected = False
    while timeout < 150:
        await RisingEdge(dut.clk)
        timeout += 1
        if dut.fuzz_o_valid.value == 1:
            valid_detected = True
            break
        if timeout % 10 == 0:
            dut._log.info(f"T={timeout} i_val={dut.fuzz_i_valid.value} f_st={dut.u_fuzzy.u_fuzzifier.r_state.value} d_st={dut.u_fuzzy.u_defuz_kp.r_state.value}")
    assert valid_detected, "Error: Timeout esperando fuzz_o_valid"
    
    dKp = int(dut.fuzz_o_delta_kp.value)
    # Debería incrementar Kp (valor positivo)
    dut._log.info(f"Fuzzy dKp para Error Grande: {dKp}")
    assert dKp > 0, "Error: Lógica difusa no aumentó Kp ante error grande."
    
    dut._log.info("[PASS] Controlador Difuso reacciona lógicamente a perturbaciones.")
