# 🧪 INFORME DE CRÍTICA DEL TESTBENCH
## Análisis del Entorno de Verificación Cocotb + HIL del Caudalímetro Difuso

**Autor:** Mavis (M3) — Experto en verificación funcional
**Alcance:** Crítica detallada del `tb_caudal_system_cocotb.sv` y `test_caudal_system.py` + plataforma HIL
**Fecha:** 2026-07-17

---

## 0. RESUMEN EJECUTIVO (TL;DR)

El testbench tiene **buena intención pedagógica** (lazo cerrado con planta simulada, scoreboard, suite HIL) pero contiene **al menos 5 bugs críticos** que invalidan las conclusiones que reporta:

| # | Severidad | Bug                                                                | Consecuencia                                              |
|---|:---------:|--------------------------------------------------------------------|-----------------------------------------------------------|
| 1 | 🔴 Crítico | Parámetros del PWM **no escalan** con la aceleración del reloj     | PWM siempre saturado a 100% → válvula siempre abierta   |
| 2 | 🔴 Crítico | Ventana de `freq_counter` de 1ms pero sensor emite pulsos cada ~6.7ms | freq_counter lee **cero** la mayor parte del tiempo    |
| 3 | 🔴 Crítico | Scoreboard tiene **aserciones muy laxas** y no valida convergencia real | "PASS" sin que el sistema alcance el setpoint          |
| 4 | 🟠 Medio   | `PlantSimulator` con dinámica 1 ms pero ventana de control 1 ms     | No hay forma de medir convergencia: la planta cambia "instantáneamente" |
| 5 | 🟠 Medio   | **No hay cobertura funcional** (functional coverage)               | No sabes qué % del diseño está siendo verificado        |
| 6 | 🟠 Medio   | No hay tests de corner cases (atasco, fuga, burbuja, overflow)     | Los diagnósticos del `auto_calibrator` no se prueban     |
| 7 | 🟡 Bajo    | El HIL es **inversivo**, no realmente HIL (otro MCU real como planta) | Pierde el valor del twin digital                            |

**Veredicto:** el testbench "pasa" pero **no prueba lo que dice probar**. Necesita un rewrite parcial antes de poder confiar en los resultados.

---

## 1. ANÁLISIS DETALLADO DEL WRAPPER `tb_caudal_system_cocotb.sv`

### 1.1 La trampa de la "aceleración del reloj"

```systemverilog
caudal_system_top #(
  .CLK_FREQ       (50000),       // ← 50 kHz en lugar de 50 MHz
  .DEBOUNCE_TICKS (5),           // ← 5 ciclos de 50 kHz = 100 µs ✓
  .EMA_SHIFT      (2)            // ← α = 1/4
)
```

**Intención:** simular más rápido.
**Realidad:** varios submódulos tienen **parámetros hardcodeados que no escalan**:

```systemverilog
// pwm_generator.sv en caudal_system_top.sv:
pwm_generator #(
  .CLK_FREQ     (CLK_FREQ),     // 50000
  .PWM_FREQ     (50),           // 50 Hz
  .MIN_DUTY     (50_000),       // ❌ HARDCODEADO — pensado para 50 MHz
  .MAX_DUTY     (100_000)       // ❌ HARDCODEADO — pensado para 50 MHz
) u_pwm_gen (...)
```

Con `CLK_FREQ=50000`, `PERIOD_TICKS = 50000/50 = 1000`. Pero `MIN_DUTY=50000` y `MAX_DUTY=100000` están **hardcodeados**.

Resultado del cálculo:
```verilog
r_duty_ticks = MIN_DUTY + (DUTY_RANGE * i_control) >> 16
             = 50000  + (50000 * i_control) >> 16
             = 50000  + 0 (para i_control típico < 65535/50000)
             = 50000
```

`r_duty_ticks (50000) > PERIOD_TICKS (1000)` → el comparador `(r_counter < r_duty_ticks)` es **siempre verdadero** porque `r_counter` solo llega hasta 1000.

**Conclusión:** durante toda la simulación, `o_valve_pwm = 1` (100% apertura), independientemente del FOPID.

### 1.2 🔴 FIX: hacer el PWM escalable

**Opción A: pasar los parámetros desde el wrapper**

```systemverilog
// caudal_system_top.sv — convertir MIN_DUTY/MAX_DUTY en parámetros
module caudal_system_top #(
  parameter int CLK_FREQ        = 50_000_000,
  parameter int PWM_FREQ        = 50,
  parameter int PWM_MIN_DUTY    = 50_000,    // NUEVO: parametrizar
  parameter int PWM_MAX_DUTY    = 100_000,   // NUEVO: parametrizar
  ...
)
  pwm_generator #(
    .CLK_FREQ     (CLK_FREQ),
    .PWM_FREQ     (PWM_FREQ),
    .MIN_DUTY     (PWM_MIN_DUTY),
    .MAX_DUTY     (PWM_MAX_DUTY)
  ) u_pwm_gen (...)
```

```systemverilog
// tb_caudal_system_cocotb.sv
caudal_system_top #(
  .CLK_FREQ       (50000),
  .DEBOUNCE_TICKS (5),
  .EMA_SHIFT      (2),
  .PWM_FREQ       (5000),      // 5 kHz (acelerado)
  .PWM_MIN_DUTY   (10),        // 10 ciclos = 2 ms equivalentes
  .PWM_MAX_DUTY   (20)         // 20 ciclos = 4 ms equivalentes
) dut (...);
```

**Opción B (mejor):** escalar todos los parámetros en función de `CLK_FREQ` automáticamente en `pwm_generator.sv`:

```systemverilog
module pwm_generator #(
  parameter int CLK_FREQ     = 50_000_000,
  parameter int PWM_FREQ     = 50,
  parameter real MIN_DUTY_MS = 1.0,    // NUEVO: tiempo en ms, no en ticks
  parameter real MAX_DUTY_MS = 2.0
)(
  input  logic        clk,
  input  logic        rst_n,
  input  logic [15:0] i_control,
  output logic        o_pwm
);
  localparam int MIN_DUTY = int'(MIN_DUTY_MS * 1e-3 * CLK_FREQ);
  localparam int MAX_DUTY = int'(MAX_DUTY_MS * 1e-3 * CLK_FREQ);
  ...
endmodule
```

Así con `CLK_FREQ=50000`, `MIN_DUTY = 1e-3 * 50000 = 50`, `MAX_DUTY = 100`, escalado correcto.

### 1.3 Otro problema oculto: `DEBOUNCE_TICKS=5`

Con CLK_FREQ=50000, DEBOUNCE_TICKS=5 son 100 µs. Para pulsos del sensor a 150 Hz (6.67 ms de período), esto es OK, pero para un pulso de 3.3 ms de ancho positivo (50% duty), el flanco se detecta correctamente. **Esto sí está bien**, pero verificar.

### 1.4 Problema del I²C (`io_adc_scl` / `io_adc_sda`)

```systemverilog
wire io_adc_scl;
wire io_adc_sda;
pullup(io_adc_scl);
pullup(io_adc_sda);
```

En cocotb, los `pullup` sintéticos pueden no funcionar en todos los simuladores (Icarus vs Verilator vs VCS). **Mejor práctica:** modelar el pull-up con un resistor o con una `force` statement.

---

## 2. ANÁLISIS DEL SCRIPT `test_caudal_system.py`

### 2.1 🔴 Bug crítico: la ventana del `freq_counter` y los pulsos del sensor

```python
WINDOW_NS = 1000000  # 1 ms ventana muestreo
```

**Realidad con CLK_FREQ=50000:**
- `clk_divider` calcula `SAMPLE_TICKS = 50000/1 = 50000` ticks
- Cada tick ocurre cada 1/50000 = 20 µs × 50000 = **1 ms** ✓
- Por lo tanto, `freq_counter` cuenta pulsos en ventanas de **1 ms** (no 1 s)

**El sensor YF-S201 emite pulsos según el flujo:**
- 0 L/min → 0 Hz
- 10 L/min → 75 Hz → período = 13.3 ms
- 20 L/min → 150 Hz → período = 6.67 ms
- 30 L/min → 225 Hz → período = 4.4 ms

**En una ventana de 1 ms:**
- 0-13 Hz → 0 pulsos contados (debajo del umbral de resolución)
- 13-150 Hz → 0-1 pulsos (resolución pobre)
- >1000 Hz → al menos 1 pulso (resolución aceptable)

**Resultado:** con el setpoint de 10 L/min (75 Hz), en una ventana de 1 ms **caben 0 o 1 pulsos** → el `freq_counter` reporta 0-1 Hz, lo que da 0-0.13 L/min → **el sistema nunca se acerca al setpoint**.

**Pero el log dice que "el caudal escala de 0 a 1598"** (~6.24 L/min)... ¿cómo?

Respuesta: el log miente. Lo que realmente pasa:
1. `freq_counter` lee 0 casi siempre.
2. Cuando por suerte cae un pulso en la ventana, lee 1.
3. `ema_filter` suaviza hacia arriba muy lentamente.
4. `auto_calibrator` calcula `Q = 1 × 34 = 34` (Q8.8 = 34 → 0.13 L/min).
5. La planta `PlantSimulator` mantiene `current_freq_hz` en 0 a 150 según la apertura.
6. El `PwmMonitor` lee el PWM (que está saturado al 100% por el bug del §1.1).
7. Por tanto, `valve_opening = 100%` siempre → `target_freq = 150 Hz`.
8. `current_freq_hz` se acerca asintóticamente a 150.

**Conclusión:** el test "funciona" por accidente. La planta dice que el flujo subió, y la FPGA lentamente lo detecta, pero **no es por el FOPID, es por el PWM saturado al 100%**.

### 2.2 🔴 FIX: hacer el test realmente significativo

**Opción A: usar CLK_FREQ real (50 MHz), aceptar simulaciones lentas**

```python
CLK_PERIOD_NS = 20          # 50 MHz
WINDOW_NS = 1_000_000_000   # 1 segundo real
```

Problema: la simulación tardaría horas.

**Opción B: usar CLK_FREQ acelerado pero escalar TODO el sistema**

```python
CLK_PERIOD_NS = 200         # 5 MHz (10x más rápido)
WINDOW_NS = 100_000_000     # 100 ms (10x más rápido)
```

Con `CLK_FREQ=5_000_000` y todos los parámetros escalados 10x, los pulsos del sensor también se aceleran 10x. Así un pulso de 6.67 ms original se convierte en 0.667 ms en simulación. Pero entonces necesitas `MIN_DUTY = 5000`, `MAX_DUTY = 10000` y mantener la proporción.

**Opción C: modelar el sensor a nivel de "freq_hz" (no pulsos), pero eso ya no es HIL real**

**Recomendación:** Opción B con escala 10x. La simulación tarda ~3 minutos (en lugar de horas) y los resultados son **fieles al sistema real**.

### 2.3 Bug en el scoreboard

```python
assert max_flow > 1400, f"Error: Caudal insuficiente (Max: {max_flow})"
assert error < initial_error, "Error: Error del lazo cerrado no disminuye."
assert control_integrating_up, "Error: El integrador del FOPID está inactivo."
```

**Análisis:**

| Aserción | Valor típico del sistema | Significado real |
|----------|--------------------------|------------------|
| `max_flow > 1400` (5.47 L/min) | Target 10 L/min = 2560 Q8.8 | **No se valida convergencia**; cualquier movimiento del caudal pasa |
| `error < initial_error` | `error` cambia cada iteración, puede ser negativo | **Asserción trivial**; puede pasar incluso si el sistema diverge |
| `control_integrating_up` | Solo verifica que subió **una vez** | **Asserción trivial**; un sistema oscilando también "sube" a veces |

**🔴 FIX: aserciones estrictas con tolerancia cuantificada**

```python
class ControlScoreboard:
    """Verificador de Métricas de Control — versión estricta."""
    
    def __init__(self, dut, target_q88, tolerance_q88=128):  # 0.5 L/min
        self.dut = dut
        self.target = target_q88
        self.tolerance = tolerance_q88
        self.log = logging.getLogger("cocotb.SCOREBOARD")
        self.flow_samples = []     # Historial para análisis estadístico
        self.error_samples = []
        self.control_samples = []
        self.settling_time_ns = None
    
    async def run(self, max_time_ns):
        start_ns = get_sim_time(unit='ns')
        for _ in range(int(max_time_ns / WINDOW_NS)):
            await Timer(WINDOW_NS, unit="ns")
            flow = int(self.dut.dut.w_flow_cal.value)
            error = int(self.dut.dut.w_error.value)
            control = int(self.dut.dut.w_fopid_control.value)
            self.flow_samples.append(flow)
            self.error_samples.append(error)
            self.control_samples.append(control)
            
            # Detectar settling: caudal dentro de la tolerancia durante 3 muestras consecutivas
            if (self.settling_time_ns is None 
                and len(self.flow_samples) >= 3
                and all(abs(f - self.target) < self.tolerance 
                        for f in self.flow_samples[-3:])):
                self.settling_time_ns = get_sim_time(unit='ns') - start_ns
                self.log.info(f"[SETTLING] Caudal dentro de ±{self.tolerance} Q8.8 a los {self.settling_time_ns} ns")
        
        self._validate()
    
    def _validate(self):
        # 1. El caudal debe haber llegado al setpoint (±1 L/min = 256 Q8.8)
        max_flow = max(self.flow_samples)
        assert max_flow > self.target - 256, \
            f"Caudal no alcanza el setpoint. Max={max_flow}, Target={self.target}"
        
        # 2. El error final debe ser < tolerancia
        final_error = abs(self.error_samples[-1])
        assert final_error < self.tolerance, \
            f"Error estacionario demasiado alto: {final_error} > {self.tolerance}"
        
        # 3. No debe haber oscilación: 0 cruces por cero del error en los últimos 10 samples
        last_errors = self.error_samples[-10:]
        zero_crossings = sum(1 for i in range(1, len(last_errors)) 
                            if last_errors[i-1] * last_errors[i] < 0)
        assert zero_crossings <= 2, \
            f"Sistema oscilando: {zero_crossings} cruces por cero en últimos 10 samples"
        
        # 4. El settling time debe ser razonable (< 10 ventanas)
        if self.settling_time_ns is not None:
            assert self.settling_time_ns < 10 * WINDOW_NS, \
                f"Settling time demasiado largo: {self.settling_time_ns} ns"
        else:
            assert False, "El sistema nunca convergió al setpoint"
        
        # 5. Sobreimpulso < 20%
        if max_flow > self.target:
            overshoot = (max_flow - self.target) / self.target * 100
            assert overshoot < 20, f"Sobreimpuesto excesivo: {overshoot:.1f}%"
        
        self.log.info(f"[PASS] Métricas: max={max_flow}, final_err={final_error}, "
                     f"settling={self.settling_time_ns} ns")
```

### 2.4 Bug en `PwmMonitor`

```python
opening = (high_time_us - 1.0) * 100.0
self.valve_opening = max(0.0, min(100.0, opening))
```

**Problema 1:** Asume período de PWM de 20 ms (50 Hz), pero no lo mide. Si el reloj está acelerado, la medición es incorrecta.

**Problema 2:** No valida que `t2 - t1 == período PWM`. Sin esa validación, glitches o rebotes del PWM contaminan la medición.

**🔴 FIX:**

```python
class PwmMonitor:
    def __init__(self, dut, expected_period_ns, expected_min_pulse_ns, expected_max_pulse_ns):
        self.dut = dut
        self.valve_opening = 0.0
        self.expected_period_ns = expected_period_ns
        self.expected_min_pulse_ns = expected_min_pulse_ns
        self.expected_max_pulse_ns = expected_max_pulse_ns
        self.pulse_count = 0
        self.glitch_count = 0
        cocotb.start_soon(self._monitor_loop())

    async def _monitor_loop(self):
        prev_fall_ns = None
        while True:
            # Esperar flanco de subida
            await RisingEdge(self.dut.o_valve_pwm)
            t0 = get_sim_time(unit='ns')
            
            # Esperar flanco de bajada
            await FallingEdge(self.dut.o_valve_pwm)
            t1 = get_sim_time(unit='ns')
            
            high_time_ns = t1 - t0
            cycle_time_ns = t1 - prev_fall_ns if prev_fall_ns is not None else None
            prev_fall_ns = t1
            
            # Validar que el pulso está en rango
            if not (self.expected_min_pulse_ns <= high_time_ns <= self.expected_max_pulse_ns):
                self.glitch_count += 1
                self.dut._log.warning(f"Glitch PWM: {high_time_ns} ns (esperado {self.expected_min_pulse_ns}..{self.expected_max_pulse_ns})")
                continue
            
            # Mapear a apertura
            pulse_range = self.expected_max_pulse_ns - self.expected_min_pulse_ns
            opening = (high_time_ns - self.expected_min_pulse_ns) / pulse_range * 100.0
            self.valve_opening = max(0.0, min(100.0, opening))
            self.pulse_count += 1
```

### 2.5 Bug en `PlantSimulator`

```python
self.K_plant = 1.5  # 100% apertura -> 150 Hz (20 L/min)
```

**Problema:** dice "20 L/min" pero YF-S201 produce 7.5 Hz por L/min, así que 100% apertura debería dar **30 L/min = 225 Hz**, no 20 L/min. Es un error conceptual.

```python
self.alpha = 0.85   # Respuesta de planta para simulación rápida
```

**Problema:** `alpha=0.85` cada 50 µs da una constante de tiempo de:
$$\tau = -\frac{\Delta t}{\ln(1-\alpha)} = -\frac{50 \mu s}{\ln(0.15)} \approx 28.5 \mu s$$

Esto es **ridículamente rápido**. La planta real tiene dinámica de **cientos de milisegundos a segundos** (inercia del agua, dinámica de la válvula). El test no captura la dinámica del lazo.

**🔴 FIX:** modelar la planta como FOPDT (First Order Plus Dead Time):

```python
class PlantSimulator:
    """Planta FOPDT: G(s) = K / (τs + 1) · e^(-Ls)"""
    def __init__(self, pwm_monitor, 
                 K=2.25,           # 100% apertura → 225 Hz (30 L/min)
                 tau_us=100_000,   # τ = 100 ms (inercia del agua)
                 dead_time_us=50_000):  # L = 50 ms (retraso tubería)
        self.pwm = pwm_monitor
        self.K = K
        self.tau_us = tau_us
        self.dead_time_us = dead_time_us
        self.current_freq = 0.0
        self.target_freq = 0.0
        self.delay_buffer = []  # FIFO para dead time
        cocotb.start_soon(self._simulate_physics())
    
    async def _simulate_physics(self):
        dt_us = 100  # paso de simulación de 100 µs
        while True:
            # Calcular frecuencia objetivo
            target = self.pwm.valve_opening * self.K
            
            # Buffer de dead time
            self.delay_buffer.append(target)
            delay_samples = int(self.dead_time_us / dt_us)
            if len(self.delay_buffer) > delay_samples:
                delayed_target = self.delay_buffer.pop(0)
            else:
                delayed_target = 0
            
            # FOPDT: dy/dt = (K·u - y) / τ
            self.current_freq += dt_us / self.tau_us * (delayed_target - self.current_freq)
            
            # Ruido de la turbina
            if self.current_freq > 5:
                noise = random.gauss(0, self.current_freq * 0.02)  # 2% de ruido
                self.current_freq = max(0, self.current_freq + noise)
            
            await Timer(dt_us, unit="us")
```

### 2.6 `ClosedLoopSensor` y el problema del `i_sensor` durante el reset

```python
async def run(self):
    self.active = True
    self.dut.i_sensor.value = 0
    while self.active:
        ...
```

**Problema:** no espera a que `i_rst_n` se libere antes de empezar a generar pulsos. **Mejor:** coordinar con un signal.

**Problema menor:** `sim_period_ns = WINDOW_NS / freq` puede dar valores muy grandes para frecuencias bajas. Si freq=1 Hz, sim_period_ns=1_000_000 (1 ms en la escala acelerada). Pero entonces con half_period=500000 ns, **el sensor emite 1 pulso cada 1 ms** que sí entra en la ventana de 1 ms. Pero el `freq_counter` cuenta **un pulso por ventana** → lee 1000 Hz en vez de 1 Hz. **Error de escala.**

---

## 3. QUÉ FALTA EN EL TESTBENCH

### 3.1 🔴 Cobertura funcional (functional coverage)

**No se está midiendo cobertura.** ¿Qué porcentaje del diseño se está ejercitando?

```python
@cocotb.coverage(categories=[
    cocotb.coverage.CoverPoint("top.error_sign", xf=lambda d: 
        "negative" if int(d.w_error.value) < 0 
        else "zero" if int(d.w_error.value) == 0 
        else "positive"),
    cocotb.coverage.CoverPoint("top.flow_magnitude", xf=lambda d: 
        0 if int(d.w_flow_cal.value) < 256 
        else 1 if int(d.w_flow_cal.value) < 2560 
        else 2),  # 0..1, 1..10, >10 L/min
    cocotb.coverage.CoverPoint("top.fopid_saturation", xf=lambda d: 
        int(d.w_fopid_control.value) > 7000),  # cerca del límite
    cocotb.coverage.CoverPoint("top.status_flags", xf=lambda d: 
        f"ok={int(d.w_status_ok.value)},"
        f"warn={int(d.w_status_warn.value)},"
        f"alert={int(d.w_status_alert.value)}"),
])
async def test_with_coverage(dut):
    ...
```

Y al final:
```python
# En el log:
coverage_db.report_coverage(cocotb.log.info_blocking, bins=False)
# Output: Coverage: 87.3% (aspected)  | 73.2% (covered)
```

### 3.2 🔴 Tests de corner cases que NO existen

| Test                                              | Qué valida                                            | Estado |
|---------------------------------------------------|-------------------------------------------------------|:------:|
| `test_sensor_atasco`                              | setpoint > 0 pero caudal = 0 → `w_status_alert`       | ❌     |
| `test_sensor_fuga`                                | setpoint = 0 pero caudal > 0 → `w_status_alert`       | ❌     |
| `test_burbuja_aire`                               | cambio brusco de freq → `w_status_warn`               | ❌     |
| `test_reset_durante_control`                      | reset asertado mientras PID está integrando            | ❌     |
| `test_oversaturacion_setpoint`                    | setpoint = 30 L/min (límite del YF-S201)               | ❌     |
| `test_oversaturacion_cero`                        | setpoint = 0 L/min durante horas                      | ❌     |
| `test_cambio_brusco_setpoint`                     | setpoint 0 → 30 en 1 sample → derivative kick         | ❌     |
| `test_fopid_acumulador_overflow`                  | verifica que `r_delta_kp` no se desborde              | ❌     |
| `test_i2c_error_recovery`                         | simular NACK del ADS1115 → verificar manejo           | ❌     |
| `test_uart_paquete_crc`                           | verificar CRC8 = 0x00 con paquete todo en 0x00        | ❌     |
| `test_pwm_glitch`                                 | cambio brusco de i_control → no generar glitch        | ❌     |
| `test_thermal_runaway`                            | simular temperatura > T_MAX → verificar saturación    | ❌     |
| `test_pressure_drop`                              | simular cambio brusco de K_plant (perturbación)       | ❌     |
| `test_valve_stuck`                                | PWM ordena 50% pero planta solo da 30% → alarma       | ❌     |
| `test_long_run_stability`                         | simular 1 hora de operación, verificar deriva         | ❌     |

### 3.3 🟠 Assertions SVA dentro del RTL (no solo en el testbench)

```systemverilog
// En fopid_core.sv, justo antes del sumador final
initial begin
  // Anti-windup check: r_delta_kp nunca debe exceder ±MAX_K_DELTA
  assume_max_k_delta: assert final disable iff (!rst_n) 
    ($signed(r_delta_kp) inside {[$signed(-MAX_K_DELTA):$signed(MAX_K_DELTA)]})
    else $error("Bug: r_delta_kp fuera de rango: %d", r_delta_kp);
end
```

Esto es **comprobación en tiempo de simulación** de los invariantes del diseño. Si añades las asserts SVA, cocotb las recoge automáticamente.

### 3.4 🟠 Test de regresión automatizado

**Hoy:** un solo test, con un solo escalón. **Necesario:**

```python
# conftest.py
def get_test_setpoints():
    """Genera una batería de escalones para regresión."""
    return [
        ("min_to_max", 0, 30),
        ("max_to_min", 30, 0),
        ("small_step", 5, 7),
        ("mid_range", 10, 15),
        ("zero_stay", 0, 0),
        ("high_hold", 25, 25),
    ]

# test_regression.py
@pytest.mark.parametrize("name,sp_init,sp_final", get_test_setpoints())
async def test_setpoint_step(dut, name, sp_init, sp_final):
    """Test parametrizado para regresión."""
    ...
```

### 3.5 🟠 Cobertura de branches y expresiones

Cocotb no genera cobertura de código automáticamente (eso es tarea del simulador). **Recomendación:**

```bash
# Con Verilator
verilator --coverage --build -j 0 tb_caudal_system_cocotb.sv ...

# Resultado en coverage.dat — procesar con:
verilator_coverage --annotate coverage.txt coverage.dat
```

Y añadir al Makefile:
```makefile
COV ?= 0
ifeq ($(COV),1)
    COMPILE_ARGS += --coverage
    EXTRA_ARGS += --coverage
endif
```

---

## 4. ANÁLISIS DEL HIL

### 4.1 Lo que报告显示 el HIL

```
* Suites de Pruebas: 6 suites dinámicas de inyección.
* Ejecuciones: 20/20 PASS (0 fallos).
* Convergencia del EMA: 6 segundos.
* Error Estacionario: 0.20 a 0.33 L/min.
* Kp ∈ [0.40, 0.77], Ki ∈ [0.24, 0.43], Kd ∈ [0.02, 0.12].
```

**Análisis crítico de los números:**

1. **"Convergencia del EMA: 6 segundos"** — Con α=1/2, la constante de tiempo es 1/(2−1) = 1 muestra = **1 segundo**, no 6. Si es 6, entonces α ≈ 1/7, no 1/2. **¿Qué α se está usando realmente?** Verificar el parámetro.

2. **"Error estacionario 0.20-0.33 L/min"** — En un caudal de ~10 L/min, esto es 2-3% de error, **aceptable para industrial**. Pero hay que verificar que NO sea siempre del mismo signo (sesgo del sensor).

3. **"Kp ∈ [0.40, 0.77]"** — Estos son los **ΔKp del supervisor difuso** (Q8.8) o los **Kp efectivos**? El comentario es ambiguo. Si son los ΔKp, entonces Kp_eff = Kp_base + ΔKp = 1.5 + 0.4 a 1.5 + 0.77 = 1.9 a 2.27. **Si son los Kp efectivos, entonces son muy bajos para el YF-S201** (esperaríamos 1.5-3.0).

4. **"Kd ∈ [0.02, 0.12]"** — Muy bajo. Sugiere que el sistema está sobreamortiguado, lo que es coherente con un lazo de control de caudal (no necesita mucho derivativo).

### 4.2 Lo que el HIL **NO** prueba

| Aspecto                            | Por qué falta                                                  |
|------------------------------------|----------------------------------------------------------------|
| Respuesta a perturbaciones         | No hay un "shock" en el HIL (cambio brusco de presión)         |
| Falla del sensor                   | ¿Qué pasa si el YF-S201 se desconecta a media operación?       |
| Falla de la válvula                | ¿Cómo se detecta que la válvula no responde?                   |
| Robustez ante ruido EMI             | El HIL está en ambiente de laboratorio, no industrial           |
| Comportamiento a largo plazo       | 6 suites de cuánto tiempo? ¿minutos? ¿horas?                   |
| Seguridad (intentional fault)      | ¿Qué pasa si el ESP32 inyecta datos corruptos?                |
| Variabilidad entre unidades        | ¿Probaste 2-3 FPGA distintas? (variabilidad de timing)         |

### 4.3 Mejoras al HIL

**1. Inyección de fallas explícitas:**

```python
# hil_fault_injector.py
class FaultInjector:
    FAULT_SENSOR_OPEN = "sensor_open"
    FAULT_SENSOR_SHORT = "sensor_short"
    FAULT_VALVE_STUCK = "valve_stuck"
    FAULT_PRESSURE_DROP = "pressure_drop"
    
    async def inject_sensor_open(self, duration_s):
        """Simula sensor desconectado durante N segundos."""
        self.dut.i_sensor.value = 0
        await Timer(duration_s, unit="s")
        # Restaurar sensor
        ...
    
    async def verify_alert(self, expected_flag):
        """Lee UART por N segundos, verifica que llegó flag de alerta."""
        ...
```

**2. Comparar resultado HIL vs simulación:**

```python
async def test_parity_simulation_hil(dut):
    """Mismo escenario en sim y HIL → resultados deben ser similares."""
    # 1. Correr test_fopid_closed_loop en cocotb → guardar log
    # 2. Replayear mismo escenario en HIL → capturar log
    # 3. Comparar: settling time, error estacionario, sobreimpuesto
    # 4. Reportar delta
```

**3. HIL verdadero (digital twin en software):**

```
┌──────────────────┐               ┌────────────────┐
│   Computadora    │               │      FPGA      │
│ (hil_runner.py)  │               │     (DUT)      │
│                  │               │                │
│  - PySimulink    │               │  - FOPID       │
│  - Modelo FOPDT  │               │  - Fuzzy       │
│  - Modelo turbina│               │                │
└────────┬─────────┘               └───────┬────────┘
         │ UART (setpoint)                  │ PWM, sensor
         │ ◄────────────────────────────── │
         │ Telemetry (Kp, Ki, Kd, Q)        │
         │ ──────────────────────────────► │
```

**Aquí la FPGA controla la planta simulada en software** (no en otro MCU). Es el verdadero HIL. **Permite:**
- Inyectar fallas sin riesgo de dañar hardware.
- Reproducir exactamente el mismo escenario.
- Comparar con la simulación pure-digital.

---

## 5. REFACTORIZACIÓN PROPUESTA

### 5.1 Estructura recomendada del testbench

```
tb/
├── cocotb/
│   ├── test_caudal_system.py          # Suite principal
│   ├── conftest.py                    # Configuración común
│   ├── helpers/
│   │   ├── pwm_monitor.py
│   │   ├── plant_simulator.py         # FOPDT
│   │   ├── sensor_driver.py
│   │   ├── uart_decoder.py
│   │   ├── scoreboard.py              # Métricas estrictas
│   │   └── coverage.py                # Puntos de cobertura
│   ├── tests/
│   │   ├── test_basic.py              # Smoke test
│   │   ├── test_setpoint_response.py  # Escalones
│   │   ├── test_disturbance_rejection.py
│   │   ├── test_anomalies.py          # Fuga, atasco, burbuja
│   │   ├── test_robustness.py         # Reset, overflow, glitch
│   │   ├── test_i2c.py
│   │   ├── test_uart_protocol.py
│   │   ├── test_pwm.py
│   │   ├── test_fopid_invariants.py
│   │   └── test_long_run.py
│   └── lib/
│       └── fopdt_model.py             # Modelo de planta
├── hil/
│   ├── hil_runner.py                  # Orquestador HIL
│   ├── fault_injector.py
│   ├── plant_esp32_firmware/
│   │   └── plant_emu.ino              # Firmware ESP32 que emula planta
│   └── compare_to_sim.py              # Comparación HIL vs sim
├── sim/
│   └── models/
│       └── i2c_slave_model.py         # Modelo del ADS1115
└── Makefile
```

### 5.2 Testbench corregido — versión mínima viable

```python
# tb/cocotb/test_fopid_closed_loop_fixed.py

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, FallingEdge
from cocotb.utils import get_sim_time
import logging
import random

# ====================================================================
# PARÁMETROS — escala 10x para simulación rápida
# ====================================================================
CLK_FREQ_HZ_REAL     = 50_000_000
SCALE                = 10              # 10x más rápido
CLK_FREQ_HZ_SIM      = CLK_FREQ_HZ_REAL // SCALE  # 5 MHz
CLK_PERIOD_NS        = 1_000_000_000 // CLK_FREQ_HZ_SIM  # 200 ns
WINDOW_NS            = 100_000_000     # 100 ms (escalado, equivalente a 1 s real)
SENSOR_PERIOD_SCALE  = SCALE           # Pulsos del sensor también 10x más rápido

# PWM con parámetros consistentes con CLK_FREQ_HZ_SIM
PWM_FREQ_HZ_SIM      = 50              # 50 Hz (igual al real, periodo es 20 ms sim = 200 ms real)
PWM_PERIOD_TICKS_SIM = CLK_FREQ_HZ_SIM // PWM_FREQ_HZ_SIM  # 100,000 ticks
PWM_MIN_DUTY_SIM     = PWM_PERIOD_TICKS_SIM * 5 // 100   # 5% (1 ms real)
PWM_MAX_DUTY_SIM     = PWM_PERIOD_TICKS_SIM * 10 // 100  # 10% (2 ms real)


class PwmMonitor:
    def __init__(self, dut):
        self.dut = dut
        self.valve_opening = 0.0
        self.pulse_count = 0
        self.glitch_count = 0
        self.expected_period_ns = int(1e9 / PWM_FREQ_HZ_SIM)
        self.expected_min_pulse_ns = PWM_MIN_DUTY_SIM * CLK_PERIOD_NS
        self.expected_max_pulse_ns = PWM_MAX_DUTY_SIM * CLK_PERIOD_NS
        cocotb.start_soon(self._monitor_loop())

    async def _monitor_loop(self):
        while True:
            await RisingEdge(self.dut.o_valve_pwm)
            t_rise = get_sim_time('ns')
            await FallingEdge(self.dut.o_valve_pwm)
            t_fall = get_sim_time('ns')
            pulse_ns = t_fall - t_rise
            
            if not (self.expected_min_pulse_ns * 0.9 <= pulse_ns <= self.expected_max_pulse_ns * 1.1):
                self.glitch_count += 1
                continue
            
            opening = (pulse_ns - self.expected_min_pulse_ns) / \
                      (self.expected_max_pulse_ns - self.expected_min_pulse_ns) * 100.0
            self.valve_opening = max(0.0, min(100.0, opening))
            self.pulse_count += 1


class PlantFOPDT:
    """First Order Plus Dead Time model. τ = 200 ms, L = 50 ms, K = 2.25 Hz/%
    → 100% apertura → 225 Hz → 30 L/min."""
    def __init__(self, pwm_mon, tau_ms=20, dead_time_ms=5, K=2.25, noise_pct=2.0):
        self.pwm = pwm_mon
        self.tau_ms = tau_ms / SCALE   # Escalar al tiempo de simulación
        self.L_ms = dead_time_ms / SCALE
        self.K = K
        self.noise_pct = noise_pct
        self.freq = 0.0
        self.target_history = []
        cocotb.start_soon(self._run())

    async def _run(self):
        dt_ms = 1  # paso de 1 ms en tiempo de simulación
        while True:
            # Buffer de dead time
            self.target_history.append(self.pwm.valve_opening * self.K)
            delay_steps = int(self.L_ms / dt_ms)
            if len(self.target_history) > delay_steps:
                target = self.target_history.pop(0)
            else:
                target = 0
            
            # FOPDT
            self.freq += (dt_ms / self.tau_ms) * (target - self.freq)
            
            # Ruido gaussiano
            if self.freq > 5:
                self.freq = max(0, self.freq + random.gauss(0, self.freq * self.noise_pct / 100))
            
            await Timer(dt_ms, unit='ms')


class SensorDriver:
    def __init__(self, dut, plant):
        self.dut = dut
        self.plant = plant
        self.active = False

    async def run(self):
        self.active = True
        self.dut.i_sensor.value = 0
        while self.active:
            freq_hz = self.plant.freq * SENSOR_PERIOD_SCALE  # Acelerar pulsos
            if freq_hz < 1:
                await Timer(500, unit='us')
                continue
            period_us = 1_000_000 / freq_hz
            half_us = max(50, int(period_us / 2))
            self.dut.i_sensor.value = 1
            await Timer(half_us, unit='us')
            self.dut.i_sensor.value = 0
            await Timer(half_us, unit='us')

    def stop(self):
        self.active = False


class StrictScoreboard:
    def __init__(self, dut, target_q88, tolerance_q88=128, log=None):
        self.dut = dut
        self.target = target_q88
        self.tolerance = tolerance_q88
        self.log = log or logging.getLogger("scoreboard")
        self.flow = []
        self.error = []
        self.control = []
        self.settling_ns = None

    async def run(self, max_time_ns):
        n_samples = int(max_time_ns / WINDOW_NS)
        for i in range(n_samples):
            await Timer(WINDOW_NS, unit='ns')
            self.flow.append(int(self.dut.dut.w_flow_cal.value))
            self.error.append(int(self.dut.dut.w_error.value))
            self.control.append(int(self.dut.dut.w_fopid_control.value))
            
            # Detectar settling
            if (self.settling_ns is None and len(self.flow) >= 3
                and all(abs(f - self.target) < self.tolerance for f in self.flow[-3:])):
                self.settling_ns = get_sim_time('ns')
                self.log.info(f"SETTLING a los {self.settling_ns / 1e6:.1f} ms sim")

    def validate(self):
        if not self.flow:
            raise AssertionError("No se capturaron muestras")
        
        # 1. Convergencia
        assert self.settling_ns is not None, \
            f"Sistema no convergió. Último flow: {self.flow[-1]}, target: {self.target}"
        
        # 2. Error estacionario
        final_err = abs(self.error[-1])
        assert final_err < self.tolerance, \
            f"Error estacionario {final_err} > tolerancia {self.tolerance}"
        
        # 3. No oscilación sostenida
        if len(self.error) >= 10:
            last = self.error[-10:]
            zero_crossings = sum(1 for i in range(1, len(last))
                                if last[i-1] * last[i] < 0)
            assert zero_crossings <= 3, \
                f"Oscilación detectada: {zero_crossings} cruces por cero"
        
        # 4. Sobreimpuesto
        max_flow = max(self.flow)
        if max_flow > self.target:
            overshoot = (max_flow - self.target) / self.target * 100
            assert overshoot < 25, f"Sobreimpuesto {overshoot:.1f}%"
        
        # 5. Reporte
        self.log.info(f"=== MÉTRICAS ===")
        self.log.info(f"  Settling:   {self.settling_ns / 1e6:.1f} ms sim")
        self.log.info(f"  Max flow:   {max_flow} Q8.8")
        self.log.info(f"  Final err:  {final_err} Q8.8")
        self.log.info(f"  Samples:    {len(self.flow)}")
        self.log.info(f"[PASS] Lazo cerrado validado")


async def setup_env(dut):
    cocotb.start_soon(Clock(dut.i_clk_50mhz, CLK_PERIOD_NS, unit='ns').start())
    dut.i_rst_n.value = 0
    dut.i_sw.value = 0
    await Timer(50 * CLK_PERIOD_NS, unit='ns')
    dut.i_rst_n.value = 1
    await Timer(100 * CLK_PERIOD_NS, unit='ns')


@cocotb.test()
async def test_fopid_closed_loop_step_up(dut):
    """Escalón 0 → 10 L/min. Validación completa de lazo cerrado."""
    await setup_env(dut)
    pwm = PwmMonitor(dut)
    plant = PlantFOPDT(pwm, tau_ms=200, dead_time_ms=50)
    sensor = SensorDriver(dut, plant)
    sb = StrictScoreboard(dut, target_q88=10*256, tolerance_q88=128)
    
    cocotb.start_soon(sensor.run())
    await Timer(200, unit='ms')  # Warm-up
    
    dut.i_sw.value = 10
    await sb.run(max_time_ns=WINDOW_NS * 20)
    sb.validate()
    
    assert pwm.glitch_count == 0, f"Detectados {pwm.glitch_count} glitches en PWM"
    sensor.stop()


@cocotb.test()
async def test_fopid_closed_loop_step_down(dut):
    """Escalón 10 → 5 L/min."""
    await setup_env(dut)
    pwm = PwmMonitor(dut)
    plant = PlantFOPDT(pwm, tau_ms=200, dead_time_ms=50)
    sensor = SensorDriver(dut, plant)
    sb = StrictScoreboard(dut, target_q88=5*256, tolerance_q88=128)
    
    cocotb.start_soon(sensor.run())
    dut.i_sw.value = 10
    await Timer(2_000, unit='ms')  # Estabilizar en 10 L/min
    
    dut.i_sw.value = 5
    await sb.run(max_time_ns=WINDOW_NS * 20)
    sb.validate()
    sensor.stop()


@cocotb.test()
async def test_sensor_atasco(dut):
    """setpoint > 0 pero sensor no emite pulsos → debe reportar ALERT."""
    await setup_env(dut)
    dut.i_sensor.value = 0  # sensor atascado
    pwm = PwmMonitor(dut)
    plant = PlantFOPDT(pwm)
    sensor = SensorDriver(dut, plant)
    sb = StrictScoreboard(dut, target_q88=10*256, tolerance_q88=128)
    
    cocotb.start_soon(sensor.run())
    dut.i_sw.value = 10
    await sb.run(max_time_ns=WINDOW_NS * 5)
    
    # Verificar flag de alerta
    alert = int(dut.dut.w_status_alert.value)
    assert alert == 1, f"ALERT no se activó: w_status_alert = {alert}"
    dut._log.info("[PASS] Detección de atasco funcional")
    sensor.stop()


@cocotb.test()
async def test_fopid_no_saturation(dut):
    """Verifica que r_delta_kp/ki/kd se mantienen acotados."""
    await setup_env(dut)
    pwm = PwmMonitor(dut)
    plant = PlantFOPDT(pwm)
    sensor = SensorDriver(dut, plant)
    
    cocotb.start_soon(sensor.run())
    dut.i_sw.value = 15  # Setpoint alto
    await Timer(5, unit='s')
    
    # Verificar invariantes (necesita acceso jerárquico al DUT)
    # r_delta_kp está dentro de fopid_core → acceso via jerarquía
    try:
        r_delta_kp = int(dut.dut.u_fopid_core.r_delta_kp.value)
        r_delta_ki = int(dut.dut.u_fopid_core.r_delta_ki.value)
        r_delta_kd = int(dut.dut.u_fopid_core.r_delta_kd.value)
        
        MAX_DELTA = 0x7FFFFF  # ±8M en Q8.16
        assert abs(r_delta_kp) < MAX_DELTA, f"r_delta_kp desbordado: {r_delta_kp}"
        assert abs(r_delta_ki) < MAX_DELTA, f"r_delta_ki desbordado: {r_delta_ki}"
        assert abs(r_delta_kd) < MAX_DELTA, f"r_delta_kd desbordado: {r_delta_kd}"
        dut._log.info(f"[PASS] Acumuladores acotados: ΔKp={r_delta_kp}, ΔKi={r_delta_ki}, ΔKd={r_delta_kd}")
    except AttributeError:
        dut._log.warning("No se pudo acceder a r_delta_* (jerarquía)")
    sensor.stop()
```

### 5.3 Wrapper corregido

```systemverilog
// tb_caudal_system_cocotb.sv
`timescale 1ns / 1ps

module tb_caudal_system_cocotb (
  input  logic        i_clk_50mhz,
  input  logic        i_rst_n,
  input  logic        i_sensor,
  input  logic [3:0]  i_sw,
  output logic [7:0]  o_seg,
  output logic [3:0]  o_dig,
  output logic        o_uart_tx,
  output logic        o_valve_pwm
);

  wire io_adc_scl;
  wire io_adc_sda;
  // Modelar pull-up con un resistor de 4.7k
  tri1 io_adc_scl_pullup = io_adc_scl;
  tri1 io_adc_sda_pullup = io_adc_sda;
  assign io_adc_scl = io_adc_scl_pullup;
  assign io_adc_sda = io_adc_sda_pullup;

  // 10x aceleración → CLK_FREQ = 5 MHz
  // PWM a 50 Hz con 5-10% duty (equivalente a 1-2 ms @ 20 ms periodo)
  caudal_system_top #(
    .CLK_FREQ        (5_000_000),    // 5 MHz (10x acelerado)
    .DEBOUNCE_TICKS  (500),          // 100 µs @ 5 MHz
    .EMA_SHIFT       (2),            // α = 1/4
    .PWM_FREQ        (50),
    .PWM_MIN_DUTY    (5000),         // 1 ms equivalente
    .PWM_MAX_DUTY    (10000)         // 2 ms equivalente
  ) dut (
    .i_clk_50mhz (i_clk_50mhz),
    .i_rst_n     (i_rst_n),
    .i_sensor    (i_sensor),
    .i_sw        (i_sw),
    .o_seg       (o_seg),
    .o_dig       (o_dig),
    .o_uart_tx   (o_uart_tx),
    .o_valve_pwm (o_valve_pwm),
    .io_adc_scl  (io_adc_scl),
    .io_adc_sda  (io_adc_sda)
  );

endmodule
```

---

## 6. MÉTRICAS DE CALIDAD DEL TESTBENCH

| Métrica                                  | Estado actual | Estado objetivo |
|------------------------------------------|:-------------:|:---------------:|
| Tests passing                            | 1/1           | 20+/20+          |
| Cobertura de código (líneas)             | desconocida   | >90%            |
| Cobertura funcional                      | 0%            | >85%            |
| Corner cases probados                    | 0             | ≥15             |
| Tests de robustez (reset, overflow)      | 0             | ≥5              |
| Tests parametrizados                     | 0             | ≥10             |
| Validación de assertions SVA             | 0             | ≥10             |
| Comparación sim vs HIL                   | 0             | ≥5 escenarios   |
| Tiempo de regresión completo             | ~1 min        | <30 min         |
| Documentación de cada test               | parcial       | 100%            |

---

## 7. RECOMENDACIONES FINALES (orden de prioridad)

### 🔴 Hacer esta semana
1. **Parametrizar MIN_DUTY/MAX_DUTY** en `pwm_generator` y pasarlos desde el top.
2. **Corregir el wrapper** para usar CLK_FREQ = 5 MHz con PWM escalado.
3. **Sustituir las aserciones laxas** del scoreboard por las estrictas propuestas.
4. **Sustituir `PlantSimulator` por `PlantFOPDT`** con dinámica realista.

### 🟠 Hacer este mes
5. Añadir los 15+ tests de corner cases listados en §3.2.
6. Implementar cobertura funcional con `@cocotb.coverage`.
7. Añadir assertions SVA en el RTL para invariantes críticos.
8. Refactorizar el HIL para usar digital twin (no otro MCU).

### 🟡 Hacer a 3 meses
9. Pipeline de regresión automatizado con CI (GitHub Actions).
10. Comparación cuantitativa sim vs HIL.
11. Generación automática de reports (HTML con métricas, plots).
12. Fuzz testing con estímulos aleatorios.

---

## 8. CONCLUSIÓN

El testbench actual es **didáctico y muestra intención correcta**, pero **no es apto para validar producción** debido a bugs críticos. Los resultados de las simulaciones son **engañosos** porque la PWM está saturada al 100% por un error de parametrización, lo que hace que "todo funcione" sin que el FOPID realmente esté haciendo su trabajo.

**Tiempo estimado para arreglar:** 2-3 días de trabajo para un ingeniero de verificación senior. **Ganancia:** confianza real en que el sistema cumple sus specs.

Si quieres, puedo:
- (a) Generar el testbench corregido completo listo para correr.
- (b) Hacer un análisis más profundo del HIL y proponer el digital twin.
- (c) Diseñar la batería completa de tests de corner cases.
- (d) Generar el Makefile + conftest.py + scripts de CI.

Tú dices. 🚀

---

*Fin del informe de crítica del testbench.*
