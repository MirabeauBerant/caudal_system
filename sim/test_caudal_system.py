#=============================================================================
# test_caudal_system.py — Testbench Profesional Cocotb (Lazo Cerrado FOPID)
#=============================================================================
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, FallingEdge, First
from cocotb.utils import get_sim_time
import random
import logging
import math
import collections

CLK_PERIOD_NS = 20
WINDOW_NS = 1000000
# Periodo PWM en simulacion: PERIOD_TICKS = CLK_FREQ/PWM_FREQ = 50000/1000 = 50 ticks de 20ns -> 1000 ns
PWM_PERIOD_NS = 1000

class PwmMonitor:
    """Monitor de PWM (Actuador).

    Mide el duty ratio de flanco a flanco (rising->falling / periodo conocido).
    Un monitor puramente edge-based se congelaria en duty 0% (señal constante en 0)
    o 100% (constante en 1); por eso cada espera lleva un timeout: si no hay flanco
    en 'timeout_ns', se infiere la apertura a partir del nivel actual de la señal.
    Eficiente: solo despierta en flancos PWM (~1000/ms) en vez de en cada flanco de
    reloj (50000/ms), que hundia la velocidad de simulacion.
    opening = high_time / PWM_PERIOD_NS * 100 (%).
    """
    def __init__(self, dut, timeout_ns=None):
        self.dut = dut
        self.valve_opening = 0.0
        self._timeout_ns = timeout_ns or (3 * PWM_PERIOD_NS)
        cocotb.start_soon(self._monitor_loop())

    async def _monitor_loop(self):
        while True:
            t0 = get_sim_time(unit='ns')
            await First(RisingEdge(self.dut.o_valve_pwm), Timer(self._timeout_ns, unit='ns'))
            if get_sim_time(unit='ns') - t0 >= self._timeout_ns:
                # Sin flanco ascendente: señal constante (0% o 100%)
                try:
                    lvl = int(self.dut.o_valve_pwm.value)
                except ValueError:
                    lvl = 0
                self.valve_opening = 100.0 if lvl == 1 else 0.0
                continue

            t_rise = get_sim_time(unit='ns')
            await First(FallingEdge(self.dut.o_valve_pwm), Timer(self._timeout_ns, unit='ns'))
            if get_sim_time(unit='ns') - t_rise >= self._timeout_ns:
                # Sin flanco descendente: señal constante en 1 -> 100%
                self.valve_opening = 100.0
                continue

            t_fall = get_sim_time(unit='ns')
            high_time = t_fall - t_rise
            self.valve_opening = max(0.0, min(100.0, high_time / PWM_PERIOD_NS * 100.0))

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
        self.pwm_mon = None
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

            try:
                ctrl = int(self.dut.dut.w_fopid_control.value)
            except ValueError:
                ctrl = 0
            try:
                kp  = int(self.dut.dut.w_kp_eff.value)
                ki  = int(self.dut.dut.w_ki_eff.value)
            except ValueError:
                kp = ki = 0
            try:
                open_pct = self.pwm_mon.valve_opening if hasattr(self, 'pwm_mon') else -1
            except Exception:
                open_pct = -1
            self.log.info(f"Scoreboard Check -> Flow: {actual} | Target: {target_q88} | Error: {error} | Ctrl: {ctrl} | Kp: {kp} | Ki: {ki} | Open%: {open_pct:.1f}")
            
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
    scoreboard.pwm_mon = pwm_mon

    cocotb.start_soon(sensor.run())

    # Escalón SP = 8 L/min (SW3=ON, SW4=OFF -> i_sw = 4'b0111 -> w_sw_pos = 4'b1000 -> w_sw_pos[3:2] = 2'b10)
    # Q8.8 de 8 L/min = 8 * 256 = 2048
    dut._log.info("=== ESCALÓN LAZO CERRADO SP=8 L/min ===")
    dut.i_sw.value = 0b0111
    
    # Tolerancia FOPID: Permitir 1.0 L/min estacionario
    await scoreboard.verify_settling(target_q88=2048, max_time_ns=WINDOW_NS * 40, tolerance=256)

    # Evaluar Overshoot: verificar que en estado estable la planta no oscile violentamente
    dut._log.info(f"Duty final: {pwm_mon.valve_opening:.1f}% | Freq Planta: {plant.current_freq_hz:.1f} Hz")
    
    # Escalón descenso SP = 4 L/min (~27 Hz -> Q8.8 = 1024)
    # NOTA: El decodificador de switches (caudal_system_top.sv) solo admite
    # setpoints de {0, 4, 8, 12} L/min: w_sw_pos = ~i_sw y [3:2] -> {0,4,8,12}.
    # Un valor como 5 (4'b0101) mapea de nuevo a 8 L/min (0x0800), asi que el
    # descenso valido mas cercano es 4 L/min (i_sw=4'b1000 -> w_sw_pos=4'b0111
    # -> [3:2]=2'b01 -> w_setpoint = 0x0400 = 1024 Q8.8).
    dut._log.info("=== ESCALÓN LAZO CERRADO SP=4 ===")
    dut.i_sw.value = 0b1000
    await scoreboard.verify_settling(target_q88=1024, max_time_ns=WINDOW_NS * 40, tolerance=384)

    sensor.stop()
    dut._log.info("Test de Control Lazo Cerrado FINALIZADO.")
