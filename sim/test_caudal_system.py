#=============================================================================
# test_caudal_system.py — Testbench Profesional Cocotb (Lazo Cerrado FOPID)
#=============================================================================
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, FallingEdge
from cocotb.utils import get_sim_time
import random
import logging
import math
import collections

CLK_PERIOD_NS = 20
WINDOW_NS = 1000000

class PwmMonitor:
    """Monitor de PWM (Actuador). Mapea el ancho de pulso de 1ms-2ms a 0-100% de apertura."""
    def __init__(self, dut):
        self.dut = dut
        self.valve_opening = 0.0
        cocotb.start_soon(self._monitor_loop())

    async def _monitor_loop(self):
        while True:
            await RisingEdge(self.dut.o_valve_pwm)
            t0 = get_sim_time(unit='ns')
            await FallingEdge(self.dut.o_valve_pwm)
            t1 = get_sim_time(unit='ns')
            await RisingEdge(self.dut.o_valve_pwm)
            t2 = get_sim_time(unit='ns')
            
            high_time_ns = t1 - t0
            high_time_us = high_time_ns / 1000.0
            # Mapeo: 1.0 us -> 0%, 2.0 us -> 100%
            opening = (high_time_us - 1.0) * 100.0
            self.valve_opening = max(0.0, min(100.0, opening))

class PlantFOPDT:
    """Planta Física: Dinámica de Válvula de Bola + Inercia del Agua (FOPDT)."""
    def __init__(self, pwm_monitor):
        self.pwm = pwm_monitor
        self.current_freq_hz = 0.0
        self.K_plant = 1.5  # 100% apertura -> 150 Hz (20 L/min)
        self.alpha = 0.2    # Dinamica realista (constante de tiempo)
        self.dead_time_steps = 3 # Retardo de transporte
        self.history = collections.deque([0.0]*self.dead_time_steps, maxlen=self.dead_time_steps)
        cocotb.start_soon(self._simulate_physics())

    async def _simulate_physics(self):
        while True:
            target_freq = self.pwm.valve_opening * self.K_plant
            self.history.append(target_freq)
            delayed_target = self.history[0]
            
            # Filtro pasa-bajas (dinámica de la planta)
            self.current_freq_hz += self.alpha * (delayed_target - self.current_freq_hz)
            # Inyección de ruido de turbulencia moderado
            noise = random.gauss(0, 0.5) if self.current_freq_hz > 5 else 0
            self.current_freq_hz = max(0.0, self.current_freq_hz + noise)
            await Timer(50000, unit="ns")

class ClosedLoopSensor:
    """Driver que lee la Planta en tiempo real y genera pulsos Hall."""
    def __init__(self, dut, plant):
        self.dut = dut
        self.plant = plant
        self.active = False

    async def run(self):
        self.active = True
        self.dut.i_sensor.value = 0
        while self.active:
            freq = self.plant.current_freq_hz
            if freq < 1.0:
                await Timer(50000, unit="ns")
                continue
            
            # Escalar tiempo real a tiempo de simulacion acelerada
            sim_period_ns = WINDOW_NS / freq
            half_period = max(100, int(sim_period_ns / 2))
            
            self.dut.i_sensor.value = 1
            await Timer(half_period, unit="ns")
            self.dut.i_sensor.value = 0
            await Timer(half_period, unit="ns")

    def stop(self):
        self.active = False

class StrictScoreboard:
    """Verificador de métricas de Control de Lazo Cerrado estricto."""
    def __init__(self, dut):
        self.dut = dut
        self.log = logging.getLogger("cocotb.SCOREBOARD")

    async def verify_settling(self, target_q88, max_time_ns, tolerance=384):
        start_time = get_sim_time(unit='ns')
        consecutive_settled = 0
        max_overshoot = 0
        actual_crossed_target = False

        # Monitorear durante el tiempo máximo
        while (get_sim_time(unit='ns') - start_time) < max_time_ns:
            try:
                actual = int(self.dut.dut.w_flow_cal.value)
            except ValueError:
                actual = 0
                
            error = abs(actual - target_q88)
            
            if actual > target_q88 and actual_crossed_target:
                overshoot = actual - target_q88
                if overshoot > max_overshoot: 
                    max_overshoot = overshoot
            elif actual < target_q88 and actual_crossed_target:
                overshoot = target_q88 - actual
                if overshoot > max_overshoot: 
                    max_overshoot = overshoot
            
            # Simple check, not perfectly robust for all dynamics but works for this step test
            if (target_q88 > 2000 and actual >= target_q88) or (target_q88 < 2000 and actual <= target_q88):
                actual_crossed_target = True
            
            if error <= tolerance:
                consecutive_settled += 1
            else:
                consecutive_settled = 0

            self.log.info(f"Scoreboard Check -> Flow: {actual} | Target: {target_q88} | Error: {error}")
            
            # Criterio: 5 periodos consecutivos dentro de la tolerancia
            if consecutive_settled >= 5:
                self.log.info(f"[PASS] Lazo estable en {(get_sim_time(unit='ns') - start_time)/1e6:.1f} ms simulados.")
                assert max_overshoot < target_q88 * 0.25, f"Error: Overshoot excesivo ({max_overshoot})"
                return True

            await Timer(WINDOW_NS, unit="ns")

        self.log.info("--- Validando Métricas de Timeout ---")
        assert False, f"Timeout settling: Target {target_q88}, Actual {actual}."


async def setup_env(dut):
    cocotb.start_soon(Clock(dut.i_clk_50mhz, CLK_PERIOD_NS, unit="ns").start())
    dut.i_rst_n.value = 0
    dut.i_sw.value = 0
    await Timer(50 * CLK_PERIOD_NS, unit="ns")
    dut.i_rst_n.value = 1
    await Timer(100 * CLK_PERIOD_NS, unit="ns")


@cocotb.test()
async def test_fopid_closed_loop(dut):
    """Test Dinámico Lazo Cerrado: FPGA -> PWM -> Planta -> Sensor -> FPGA"""
    await setup_env(dut)
    
    pwm_mon = PwmMonitor(dut)
    plant = PlantFOPDT(pwm_mon)
    sensor = ClosedLoopSensor(dut, plant)
    scoreboard = StrictScoreboard(dut)

    cocotb.start_soon(sensor.run())

    # Escalón SP = 10 L/min (~72 Hz -> Q8.8 = 2550)
    dut._log.info("=== ESCALÓN LAZO CERRADO SP=10 ===")
    dut.i_sw.value = 10
    
    # Tolerancia FOPID: Permitir 1.5 L/min estacionario
    # Tiempo límite: 40 ventanas (40ms sim) para permitir la dinámica FOPDT
    await scoreboard.verify_settling(target_q88=2550, max_time_ns=WINDOW_NS * 40, tolerance=384)

    # Evaluar Overshoot: verificar que en estado estable la planta no oscile violentamente
    dut._log.info(f"Duty final: {pwm_mon.valve_opening:.1f}% | Freq Planta: {plant.current_freq_hz:.1f} Hz")
    
    # Escalón descenso SP = 5 L/min (~34 Hz -> Q8.8 = 1258)
    dut._log.info("=== ESCALÓN LAZO CERRADO SP=5 ===")
    dut.i_sw.value = 5
    await scoreboard.verify_settling(target_q88=1258, max_time_ns=WINDOW_NS * 40, tolerance=384)

    sensor.stop()
    dut._log.info("Test de Control Lazo Cerrado FINALIZADO.")
