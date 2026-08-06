#=============================================================================
# test_temp_display.py — Testbench Cocotb: Pipeline Temperatura -> Display 7-Seg
#
# Proyecto : Caudalímetro Difuso Embebido en FPGA
# Pipeline : ADS1115 (I2C) -> PT100 Linearizer -> Kalman -> 7-Seg Display
#
# Verificación:
#   1. Inyección I2C esclavo BFM -> ADC raw -> Pipeline completo
#   2. Validación de cada etapa: linealización, Kalman, display mux
#   3. Decodificación de segmentos 7-seg -> verificación visual
#   4. Test de conmutación de switches (lógica negada)
#   5. Barrido de temperaturas extremas (0C, 25C, 50C, 100C)
#   6. Test de respuesta dinámica (cambio de temperatura)
#
# Ejecutar: python run_temp_display_sim.py
#=============================================================================
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, FallingEdge, with_timeout
from cocotb.utils import get_sim_time
import logging
import math

# ═══════════════════════════════════════════════════════════════════════════
#  CONSTANTES DE SIMULACIÓN
# ═══════════════════════════════════════════════════════════════════════════

CLK_PERIOD_NS  = 20          # 20 ns -> 50 MHz visual (50 kHz acelerado)
SIM_CLK_FREQ   = 50_000      # Frecuencia acelerada (Hz) del wrapper
SAMPLE_RATE    = 10           # ADS1115 cadencia de muestreo (Hz)
SAMPLE_TICKS   = SIM_CLK_FREQ // SAMPLE_RATE  # 5000 ciclos entre muestras

# Parámetros del PT100 Linearizer (deben coincidir con el RTL)
OFFSET_COUNTS  = 3648
SCALE_NUM      = 1882
SCALE_SHIFT    = 10

# Tabla BCD -> 7-Segmentos (activo bajo, sin DP)
SEG_TABLE = {
    0b100_0000: 0,  # "0"
    0b111_1001: 1,  # "1"
    0b010_0100: 2,  # "2"
    0b011_0000: 3,  # "3"
    0b001_1001: 4,  # "4"
    0b001_0010: 5,  # "5"
    0b000_0010: 6,  # "6"
    0b111_1000: 7,  # "7"
    0b000_0000: 8,  # "8"
    0b001_0000: 9,  # "9"
    0b111_1111: -1, # Apagado (supresión de cero / inválido)
}


# ═══════════════════════════════════════════════════════════════════════════
#  MODELO MATEMÁTICO DE REFERENCIA (GOLDEN MODEL)
# ═══════════════════════════════════════════════════════════════════════════

def adc_counts_for_temp(temp_c):
    """Calcula el código ADC ADS1115 esperado para una temperatura dada (C).
    
    Inversa de la ecuación del PT100 Linearizer:
      raw_corr = (temp_q88 << SCALE_SHIFT) / SCALE_NUM
      adc_raw  = raw_corr + OFFSET_COUNTS
      
    Donde temp_q88 = temp_c * 256 (formato Q8.8).
    """
    temp_q88 = int(temp_c * 256)
    # Invertir la aritmética del linealizador
    raw_corr = int((temp_q88 << SCALE_SHIFT) / SCALE_NUM)
    adc_raw  = raw_corr + OFFSET_COUNTS
    return max(0, min(32767, adc_raw))  # Clamp a rango positivo del ADS1115


def temp_from_adc_golden(adc_raw):
    """Modelo de referencia Python de pt100_linearizer.
    
    Reproduce la aritmética exacta del RTL en punto fijo.
    Retorna temperatura en C (float).
    """
    raw_corr = adc_raw - OFFSET_COUNTS
    if raw_corr <= 0:
        return 0.0
    
    # Reproducir aritmética RTL: product = raw_corr_unsigned * SCALE_NUM
    product = raw_corr * SCALE_NUM
    # t_calc = product[25:10] -> equivale a product >> 10
    t_calc_q88 = (product >> SCALE_SHIFT) & 0xFFFF
    # Saturación a 16-bit signed max
    if t_calc_q88 >= 32767:
        t_calc_q88 = 32767
    return t_calc_q88 / 256.0


def decode_7seg(segments_val, digit_en_val, num_digits=4):
    """Decodifica las salidas multiplexadas del display 7-seg.
    
    Args:
        segments_val: valor de o_seg (8 bits, activo bajo)
        digit_en_val: valor de o_dig (4 bits, activo bajo)
    
    Returns:
        tuple: (digit_index, digit_value, dp_active)
        digit_index: 0..3 (cuál dígito está activo)
        digit_value: 0..9 o -1 (apagado)
        dp_active: bool
    """
    # Determinar cuál dígito está activo (el que tiene o_dig[n] == 0)
    active_digit = -1
    for i in range(num_digits):
        if not (digit_en_val & (1 << i)):
            active_digit = i
            break
    
    if active_digit == -1:
        return (-1, -1, False)
    
    # Extraer DP (bit 7 de o_seg, activo bajo)
    dp_active = not bool(segments_val & 0x80)
    
    # Extraer segmentos (bits 6:0)
    seg_bits = segments_val & 0x7F
    
    # Decodificar segmentos a valor BCD
    digit_value = SEG_TABLE.get(seg_bits, -2)  # -2 = desconocido
    
    return (active_digit, digit_value, dp_active)


# ═══════════════════════════════════════════════════════════════════════════
#  I2C SLAVE BFM — Modelo de ADS1115 en el bus I2C
# ═══════════════════════════════════════════════════════════════════════════

class I2cSlaveBfm:
    """Modelo funcional del ADS1115 como esclavo I2C.
    
    Responde al protocolo completo:
      - INIT: Acepta escritura de config register (ACK todo)
      - POINTER WRITE: Acepta apuntador a registro de conversión
      - READ: Entrega los 16 bits del ADC value programado
    
    El valor del ADC se controla externamente via set_adc_value().
    """
    
    ADS_ADDR = 0x48  # Dirección base (7-bit)
    
    def __init__(self, dut, log):
        self.dut = dut
        self.log = log
        self.sda = dut.o_obs_sda
        self.scl = dut.o_obs_scl
        self._adc_value = 0     # Valor que entregará el esclavo (signed 16-bit)
        self._running = False
    
    def set_adc_value(self, value):
        """Programa el valor que el esclavo entregará en la próxima lectura."""
        self._adc_value = value & 0xFFFF
        self.log.info(f"[I2C-BFM] ADC value programado: {value} (0x{value & 0xFFFF:04X})")
    
    async def run(self):
        """Bucle principal del esclavo I2C — monitorea el bus y responde."""
        self._running = True
        while self._running:
            try:
                await self._wait_for_start()
                await self._handle_transaction()
            except Exception as e:
                self.log.warning(f"[I2C-BFM] Excepción en transacción: {e}")
                await Timer(CLK_PERIOD_NS * 10, unit="ns")
    
    def stop(self):
        self._running = False
    
    async def _wait_for_start(self):
        """Espera condición START: SDA cae mientras SCL está alto."""
        while self._running:
            await FallingEdge(self.sda)
            try:
                scl = int(self.scl.value)
            except ValueError:
                scl = 1  # Pullup default
            if scl == 1:
                return  # START detectado
    
    async def _handle_transaction(self):
        """Procesa una transacción I2C completa después de un START."""
        # Leer primer byte (dirección + R/W)
        addr_byte = await self._read_byte()
        addr_7bit = (addr_byte >> 1) & 0x7F
        is_read   = addr_byte & 0x01
        
        if addr_7bit != self.ADS_ADDR:
            await self._send_nack()
            return
        
        # ACK la dirección
        await self._send_ack()
        
        if is_read:
            # READ: enviar MSB y LSB del valor ADC
            msb = (self._adc_value >> 8) & 0xFF
            lsb = self._adc_value & 0xFF
            
            await self._write_byte(msb)
            # Esperar ACK del maestro (maestro ACK para pedir más datos)
            ack = await self._read_ack()
            
            await self._write_byte(lsb)
            # Esperar NACK del maestro (último byte)
            ack = await self._read_ack()
            
        else:
            # WRITE: leer bytes de datos y hacer ACK
            while True:
                data = await self._read_byte_or_stop()
                if data is None:
                    return  # STOP detectado
                await self._send_ack()
    
    async def _read_byte(self):
        """Lee 8 bits del bus SDA sincronizados con SCL."""
        byte_val = 0
        for bit_idx in range(8):
            await RisingEdge(self.scl)
            try:
                sda = int(self.sda.value)
            except ValueError:
                sda = 1
            byte_val = (byte_val << 1) | sda
            await FallingEdge(self.scl)
        return byte_val
    
    async def _read_byte_or_stop(self):
        """Lee un byte, detectando STOP anticipado."""
        byte_val = 0
        for bit_idx in range(8):
            # Esperar flanco ascendente de SCL o posible STOP
            await RisingEdge(self.scl)
            try:
                sda = int(self.sda.value)
            except ValueError:
                sda = 1
            byte_val = (byte_val << 1) | sda
            if bit_idx < 7:
                await FallingEdge(self.scl)
        await FallingEdge(self.scl)
        return byte_val
    
    async def _write_byte(self, byte_val):
        """Escribe 8 bits en SDA sincronizados con SCL (esclavo -> maestro)."""
        for bit_idx in range(7, -1, -1):
            # Esperar que SCL baje para presentar dato
            await FallingEdge(self.scl)
            bit = (byte_val >> bit_idx) & 1
            if bit == 0:
                self.dut.tb_sda_drv.value = 0
            else:
                self.dut.tb_sda_drv.value = 1
            await RisingEdge(self.scl)
        # Liberar SDA después de enviar los 8 bits
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 1
    
    async def _send_ack(self):
        """Envía ACK (SDA=0) en el 9no ciclo de reloj."""
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 0  # ACK = 0
        await RisingEdge(self.scl)
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 1  # Liberar SDA
    
    async def _send_nack(self):
        """Envía NACK (SDA=Z) en el 9no ciclo de reloj."""
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 1
        await RisingEdge(self.scl)
        await FallingEdge(self.scl)
    
    async def _read_ack(self):
        """Lee ACK/NACK del maestro en el 9no ciclo."""
        # El maestro bajará SCL, presentará el ACK, subirá SCL.
        # Esperamos al flanco ascendente de SCL para leer
        await RisingEdge(self.scl)
        try:
            ack = int(self.sda.value)
        except ValueError:
            ack = 1
        await FallingEdge(self.scl)
        return ack  # 0=ACK, 1=NACK


# ═══════════════════════════════════════════════════════════════════════════
#  DISPLAY MONITOR — Captura continua del display multiplexado
# ═══════════════════════════════════════════════════════════════════════════

class DisplayMonitor:
    """Monitorea continuamente el display 7-segmentos multiplexado.
    
    Captura los 4 dígitos en cada ciclo de refresco completo y los
    almacena como un valor numérico float (XX.XX).
    """
    
    def __init__(self, dut, log):
        self.dut = dut
        self.log = log
        self.digits = [None, None, None, None]  # [DIG1(dec), DIG2(uni), DIG3(deci), DIG4(cent)]
        self.displayed_value = None  # Valor numérico float
        self._running = False
    
    async def run(self):
        self._running = True
        while self._running:
            await RisingEdge(self.dut.i_clk_50mhz)
            try:
                seg_val = int(self.dut.o_seg.value)
                dig_val = int(self.dut.o_dig.value)
            except ValueError:
                continue
            
            active, value, dp = decode_7seg(seg_val, dig_val)
            if active >= 0 and value >= 0:
                self.digits[active] = value
            elif active >= 0 and value == -1:
                self.digits[active] = 0  # Cero suprimido = 0
            
            # Reconstruir valor numérico cuando tengamos todos los dígitos
            if all(d is not None for d in self.digits):
                # Mapeo: dig[0]=DIG1=decenas, dig[1]=DIG2=unidades, dig[2]=DIG3=décimas, dig[3]=DIG4=centésimas
                self.displayed_value = (
                    self.digits[0] * 10 +
                    self.digits[1] * 1 +
                    self.digits[2] * 0.1 +
                    self.digits[3] * 0.01
                )
    
    def stop(self):
        self._running = False
    
    def get_value(self):
        """Retorna el valor actualmente mostrado en el display."""
        return self.displayed_value
    
    def get_digits_str(self):
        """Retorna la representación string del display: 'XX.XX'."""
        if any(d is None for d in self.digits):
            return "XX.XX"
        return f"{self.digits[0]}{self.digits[1]}.{self.digits[2]}{self.digits[3]}"


# ═══════════════════════════════════════════════════════════════════════════
#  UTILIDADES DE TESTBENCH
# ═══════════════════════════════════════════════════════════════════════════

async def reset_dut(dut):
    """Ejecuta secuencia de reset completa del DUT."""
    cocotb.start_soon(Clock(dut.i_clk_50mhz, CLK_PERIOD_NS, units="ns").start())
    dut.i_rst_n.value = 0
    dut.i_sensor.value = 0
    dut.i_sw.value = 0b1111  # Todos OFF (lógica negada: 1=OFF)
    await Timer(CLK_PERIOD_NS * 100, units="ns")
    dut.i_rst_n.value = 1
    await Timer(CLK_PERIOD_NS * 50, units="ns")


def set_sw_display_mode(dut, mode):
    """Configura los switches de visualización (lógica negada).
    
    mode: 0=Caudal, 1=Temperatura, 2=Setpoint, 3=Control
    
    Los switches tienen lógica negada (pull-up):
      Switch ON  -> pin = 0
      Switch OFF -> pin = 1
    
    w_sw_pos = ~i_sw, por lo que para que w_sw_pos[1:0] == mode:
      i_sw[1:0] = ~mode[1:0]
    
    i_sw[3:2] se mantienen como están (setpoint).
    """
    current_sw = int(dut.i_sw.value)
    sw_hi = current_sw & 0b1100  # Preservar bits de setpoint
    mode_inv = (~mode) & 0b11    # Invertir para lógica negada
    dut.i_sw.value = sw_hi | mode_inv
    dut._log.info(f"[SW] Display mode={mode}, i_sw[1:0]=0b{mode_inv:02b} (negado)")


def set_sw_setpoint(dut, sp_idx):
    """Configura los switches de setpoint (lógica negada).
    
    sp_idx: 0=0L/min, 1=4L/min, 2=8L/min, 3=12L/min
    """
    current_sw = int(dut.i_sw.value)
    sw_lo = current_sw & 0b0011  # Preservar bits de display
    sp_inv = ((~sp_idx) & 0b11) << 2
    dut.i_sw.value = sp_inv | sw_lo


async def wait_sample_cycles(dut, n_samples=1):
    """Espera N ciclos de muestreo del ADS1115 (SAMPLE_TICKS cada uno)."""
    total_ns = n_samples * SAMPLE_TICKS * CLK_PERIOD_NS
    await Timer(total_ns, units="ns")


async def wait_display_refresh(dut, n_cycles=8):
    """Espera suficientes ciclos de refresco del display (4 dígitos × 2 ciclos)."""
    # MUX_COUNT_MAX = 50000 / (1000 * 4) - 1 = 11 (acelerado)
    # Cada slot = 12 ciclos. 4 dígitos = 48 ciclos por ciclo completo.
    total_ns = n_cycles * 48 * CLK_PERIOD_NS
    await Timer(total_ns, units="ns")


# ═══════════════════════════════════════════════════════════════════════════
#  SCOREBOARD
# ═══════════════════════════════════════════════════════════════════════════

class Scoreboard:
    """Contabiliza resultados de las pruebas."""
    
    def __init__(self, log):
        self.log = log
        self.total = 0
        self.passed = 0
        self.failed = 0
    
    def check(self, test_name, condition, msg_pass="", msg_fail=""):
        self.total += 1
        if condition:
            self.passed += 1
            self.log.info(f"  [PASS] {test_name}: {msg_pass}")
        else:
            self.failed += 1
            self.log.error(f"  [FAIL] {test_name}: {msg_fail}")
    
    def summary(self):
        self.log.info("=" * 70)
        self.log.info(f"  RESUMEN: {self.passed}/{self.total} pruebas pasaron "
                      f"({self.failed} fallaron)")
        self.log.info("=" * 70)
        return self.failed == 0


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 1: Verificación del Pipeline de Temperatura con I2C BFM
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_01_temp_pipeline_i2c_bfm(dut):
    """Inyecta valores ADC via I2C BFM y verifica todas las etapas del pipeline."""
    
    sb = Scoreboard(dut._log)
    dut._log.info("=" * 70)
    dut._log.info("  TEST 01: Pipeline de Temperatura con I2C Slave BFM")
    dut._log.info("=" * 70)
    
    await reset_dut(dut)
    
    # Configurar display en modo Temperatura (mode=1 -> SW1=ON)
    set_sw_display_mode(dut, mode=1)
    
    # Iniciar I2C Slave BFM
    i2c_bfm = I2cSlaveBfm(dut, dut._log)
    
    # Caso: 25.0 C -> ADC counts calculados con el golden model
    target_temp = 25.0
    adc_val = adc_counts_for_temp(target_temp)
    i2c_bfm.set_adc_value(adc_val)
    dut._log.info(f"  Temperatura objetivo: {target_temp}C -> ADC counts: {adc_val}")
    
    # Iniciar BFM en background
    bfm_task = cocotb.start_soon(i2c_bfm.run())
    
    # Esperar fase INIT del ADS1115 ctrl + primer ciclo de lectura completo
    # INIT requiere ~4 transacciones I2C + espera de sample tick + read
    await wait_sample_cycles(dut, n_samples=6)
    
    # Verificar que o_obs_adc_raw tiene un valor razonable
    try:
        raw_val_str = dut.o_obs_adc_raw.value.binstr
        dut._log.info(f"ADC Raw binstr: {raw_val_str}")
        adc_raw_obs = int(dut.o_obs_adc_raw.value.signed_integer)
        sb.check("ADC Raw capturado",
                 abs(adc_raw_obs - adc_val) < 5,
                 f"ADC={adc_raw_obs} (esperado ~{adc_val})",
                 f"ADC={adc_raw_obs} (esperado ~{adc_val}, D={abs(adc_raw_obs-adc_val)})")
    except Exception as e:
        sb.check("ADC Raw capturado", False, "", f"No se pudo leer o_obs_adc_raw: {e}")
    
    # Esperar convergencia del Kalman (3-5 muestras adicionales)
    await wait_sample_cycles(dut, n_samples=8)
    
    # Verificar temperatura Kalman filtrada
    try:
        temp_kal_q88 = int(dut.o_obs_temp_kalman.value.signed_integer)
        temp_kal_c = temp_kal_q88 / 256.0
        sb.check("Kalman convergido a 25C",
                 abs(temp_kal_c - target_temp) < 2.0,
                 f"T_kalman={temp_kal_c:.2f}C",
                 f"T_kalman={temp_kal_c:.2f}C (esperado ~{target_temp}C)")
    except Exception as e:
        sb.check("Kalman convergido", False, "", f"Error: {e}")
    
    # Verificar valor en display
    await wait_display_refresh(dut, n_cycles=20)
    try:
        display_val = int(dut.o_obs_display_val.value)
        display_temp = display_val / 256.0
        sb.check("Display muestra temperatura",
                 abs(display_temp - target_temp) < 3.0,
                 f"Display={display_temp:.2f}C",
                 f"Display={display_temp:.2f}C (esperado ~{target_temp}C)")
    except Exception as e:
        sb.check("Display muestra temperatura", False, "", f"Error: {e}")
    
    i2c_bfm.stop()
    assert sb.summary(), "Test 01 falló"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 2: Barrido de Temperaturas (Validación Punta a Punta)
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_02_temp_sweep(dut):
    """Barrido de temperaturas: 0C, 10C, 25C, 50C, 80C, 100C."""
    
    sb = Scoreboard(dut._log)
    dut._log.info("=" * 70)
    dut._log.info("  TEST 02: Barrido de Temperaturas (Golden Model)")
    dut._log.info("=" * 70)
    
    await reset_dut(dut)
    set_sw_display_mode(dut, mode=1)  # Modo temperatura
    
    i2c_bfm = I2cSlaveBfm(dut, dut._log)
    bfm_task = cocotb.start_soon(i2c_bfm.run())
    
    # Esperar INIT
    await wait_sample_cycles(dut, n_samples=4)
    
    test_temps = [0.0, 10.0, 25.0, 50.0, 80.0, 100.0]
    
    for target_temp in test_temps:
        adc_val = adc_counts_for_temp(target_temp)
        golden_temp = temp_from_adc_golden(adc_val)
        i2c_bfm.set_adc_value(adc_val)
        
        dut._log.info(f"\n  --- Inyectando T={target_temp}C (ADC={adc_val}, "
                      f"Golden={golden_temp:.2f}C) ---")
        
        # Esperar convergencia del Kalman (~10 muestras para estabilizar)
        await wait_sample_cycles(dut, n_samples=15)
        
        try:
            temp_kal_q88 = int(dut.o_obs_temp_kalman.value.signed_integer)
            temp_kal_c = temp_kal_q88 / 256.0
            
            # La tolerancia aumenta con la temperatura por el Kalman tracking
            tolerance = 3.0 if target_temp <= 50 else 5.0
            
            sb.check(f"Barrido T={target_temp}C",
                     abs(temp_kal_c - golden_temp) < tolerance,
                     f"Kalman={temp_kal_c:.2f}C (Golden={golden_temp:.2f}C)",
                     f"Kalman={temp_kal_c:.2f}C vs Golden={golden_temp:.2f}C "
                     f"(D={abs(temp_kal_c-golden_temp):.2f}C > tol={tolerance}C)")
        except Exception as e:
            sb.check(f"Barrido T={target_temp}C", False, "", f"Error: {e}")
    
    i2c_bfm.stop()
    assert sb.summary(), "Test 02 falló"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 3: Conmutación de Modos de Display (Switches Lógica Negada)
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_03_display_switch_modes(dut):
    """Verifica que los 4 modos de display conmutan correctamente."""
    
    sb = Scoreboard(dut._log)
    dut._log.info("=" * 70)
    dut._log.info("  TEST 03: Conmutación de Modos de Display")
    dut._log.info("=" * 70)
    
    await reset_dut(dut)
    
    # Verificar inversión de lógica negada
    for mode in range(4):
        set_sw_display_mode(dut, mode)
        await Timer(CLK_PERIOD_NS * 10, units="ns")
        
        try:
            sw_pos = int(dut.o_obs_sw_pos.value)
            sw_pos_lo = sw_pos & 0b11
            sb.check(f"Switch mode={mode}",
                     sw_pos_lo == mode,
                     f"w_sw_pos[1:0]={sw_pos_lo} (correcto)",
                     f"w_sw_pos[1:0]={sw_pos_lo} (esperado {mode})")
        except Exception as e:
            sb.check(f"Switch mode={mode}", False, "", f"Error: {e}")
    
    # Verificar que en modo 0 (Caudal) el display_val refleja w_flow_cal
    set_sw_display_mode(dut, mode=0)
    await Timer(CLK_PERIOD_NS * 10, units="ns")
    try:
        display_val = int(dut.o_obs_display_val.value)
        flow_cal = int(dut.o_obs_flow_cal.value)
        sb.check("Mode 0: Display = Flow Cal",
                 display_val == (flow_cal & 0xFFFF),
                 f"display={display_val}, flow_cal={flow_cal & 0xFFFF}",
                 f"display={display_val} ≠ flow_cal={flow_cal & 0xFFFF}")
    except Exception as e:
        sb.check("Mode 0: Display = Flow Cal", False, "", f"Error: {e}")
    
    # Verificar que en modo 1 (Temperatura) el display_val refleja w_temp_kalman
    set_sw_display_mode(dut, mode=1)
    await Timer(CLK_PERIOD_NS * 10, units="ns")
    try:
        display_val = int(dut.o_obs_display_val.value)
        temp_kal = int(dut.o_obs_temp_kalman.value.signed_integer)
        sb.check("Mode 1: Display = Temp Kalman",
                 display_val == (temp_kal & 0xFFFF),
                 f"display={display_val}, temp_kalman={temp_kal & 0xFFFF}",
                 f"display={display_val} ≠ temp_kalman={temp_kal & 0xFFFF}")
    except Exception as e:
        sb.check("Mode 1: Display = Temp Kalman", False, "", f"Error: {e}")
    
    # Verificar que en modo 2 (Setpoint) el display_val refleja w_setpoint
    set_sw_display_mode(dut, mode=2)
    set_sw_setpoint(dut, sp_idx=2)  # SP = 8 L/min
    await Timer(CLK_PERIOD_NS * 10, units="ns")
    try:
        display_val = int(dut.o_obs_display_val.value)
        setpoint = int(dut.o_obs_setpoint.value)
        sb.check("Mode 2: Display = Setpoint",
                 display_val == setpoint,
                 f"display={display_val}, setpoint={setpoint}",
                 f"display={display_val} ≠ setpoint={setpoint}")
    except Exception as e:
        sb.check("Mode 2: Display = Setpoint", False, "", f"Error: {e}")
    
    assert sb.summary(), "Test 03 falló"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 4: Decodificación Correcta de 7-Segmentos
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_04_seven_seg_decode(dut):
    """Verifica que los patrones de segmentos y DP son correctos para temperatura."""
    
    sb = Scoreboard(dut._log)
    dut._log.info("=" * 70)
    dut._log.info("  TEST 04: Decodificación de Display 7-Segmentos")
    dut._log.info("=" * 70)
    
    await reset_dut(dut)
    set_sw_display_mode(dut, mode=1)  # Modo temperatura
    
    i2c_bfm = I2cSlaveBfm(dut, dut._log)
    bfm_task = cocotb.start_soon(i2c_bfm.run())
    
    # Inyectar 25.00C
    target_temp = 25.0
    adc_val = adc_counts_for_temp(target_temp)
    i2c_bfm.set_adc_value(adc_val)
    
    # Esperar convergencia
    await wait_sample_cycles(dut, n_samples=20)
    
    # Monitor de display
    disp_mon = DisplayMonitor(dut, dut._log)
    disp_task = cocotb.start_soon(disp_mon.run())
    
    # Esperar varios ciclos de refresco para capturar todos los dígitos
    await wait_display_refresh(dut, n_cycles=100)
    
    disp_str = disp_mon.get_digits_str()
    disp_val = disp_mon.get_value()
    
    dut._log.info(f"  Display capturado: '{disp_str}' = {disp_val}")
    
    if disp_val is not None:
        # Esperamos algo cercano a 25.00 (±3C por convergencia Kalman)
        sb.check("Display 7-seg muestra ~25C",
                 abs(disp_val - target_temp) < 5.0,
                 f"Display='{disp_str}' ({disp_val:.2f}C)",
                 f"Display='{disp_str}' ({disp_val:.2f}C), esperado ~{target_temp}C")
    else:
        sb.check("Display 7-seg capturado", False, "", "No se pudieron capturar dígitos")
    
    # Verificar que el DP (punto decimal) está en el dígito correcto
    # El DP debe encenderse en r_active_digit==1 (DIG2, posición de unidades)
    dp_found = False
    for _ in range(200):
        await RisingEdge(dut.i_clk_50mhz)
        try:
            seg_val = int(dut.o_seg.value)
            dig_val = int(dut.o_dig.value)
        except ValueError:
            continue
        
        active, value, dp = decode_7seg(seg_val, dig_val)
        if active == 1 and dp:
            dp_found = True
            break
    
    sb.check("Punto Decimal en DIG2 (unidades)",
             dp_found,
             "DP activo en posición correcta",
             "DP no detectado en DIG2")
    
    disp_mon.stop()
    i2c_bfm.stop()
    assert sb.summary(), "Test 04 falló"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 5: Respuesta Dinámica — Cambio de Temperatura en Tiempo Real
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_05_dynamic_temp_change(dut):
    """Simula un cambio abrupto de temperatura y verifica el tracking del Kalman."""
    
    sb = Scoreboard(dut._log)
    dut._log.info("=" * 70)
    dut._log.info("  TEST 05: Respuesta Dinámica del Filtro de Kalman")
    dut._log.info("=" * 70)
    
    await reset_dut(dut)
    set_sw_display_mode(dut, mode=1)
    
    i2c_bfm = I2cSlaveBfm(dut, dut._log)
    bfm_task = cocotb.start_soon(i2c_bfm.run())
    
    # Fase 1: Estabilizar a 20C
    temp_initial = 20.0
    adc_val = adc_counts_for_temp(temp_initial)
    i2c_bfm.set_adc_value(adc_val)
    dut._log.info(f"  Fase 1: Estabilizando a {temp_initial}C (ADC={adc_val})")
    
    await wait_sample_cycles(dut, n_samples=20)
    
    try:
        temp_before = int(dut.o_obs_temp_kalman.value.signed_integer) / 256.0
        sb.check("Estabilización inicial",
                 abs(temp_before - temp_initial) < 3.0,
                 f"T={temp_before:.2f}C",
                 f"T={temp_before:.2f}C (esperado ~{temp_initial}C)")
    except Exception as e:
        sb.check("Estabilización inicial", False, "", f"Error: {e}")
    
    # Fase 2: Cambio abrupto a 60C
    temp_final = 60.0
    adc_val_new = adc_counts_for_temp(temp_final)
    i2c_bfm.set_adc_value(adc_val_new)
    dut._log.info(f"  Fase 2: Cambio abrupto a {temp_final}C (ADC={adc_val_new})")
    
    # Esperar convergencia del Kalman (necesita varias muestras para seguir el escalón)
    await wait_sample_cycles(dut, n_samples=25)
    
    try:
        temp_after = int(dut.o_obs_temp_kalman.value.signed_integer) / 256.0
        # El Kalman debería haber convergido razonablemente hacia 60C
        sb.check("Tracking de escalón 20->60C",
                 abs(temp_after - temp_final) < 5.0,
                 f"T_final={temp_after:.2f}C (objetivo={temp_final}C)",
                 f"T_final={temp_after:.2f}C (objetivo={temp_final}C, "
                 f"D={abs(temp_after-temp_final):.2f}C)")
    except Exception as e:
        sb.check("Tracking de escalón", False, "", f"Error: {e}")
    
    # Verificar que el display refleja la nueva temperatura
    await wait_display_refresh(dut, n_cycles=20)
    try:
        display_val = int(dut.o_obs_display_val.value)
        display_temp = display_val / 256.0
        sb.check("Display actualizado tras cambio",
                 abs(display_temp - temp_final) < 8.0,
                 f"Display={display_temp:.2f}C",
                 f"Display={display_temp:.2f}C (esperado ~{temp_final}C)")
    except Exception as e:
        sb.check("Display actualizado", False, "", f"Error: {e}")
    
    i2c_bfm.stop()
    assert sb.summary(), "Test 05 falló"


# ═══════════════════════════════════════════════════════════════════════════
#  TEST 6: Condiciones de Borde — Cero Grados y Saturación
# ═══════════════════════════════════════════════════════════════════════════

@cocotb.test()
async def test_06_boundary_conditions(dut):
    """Verifica comportamiento en condiciones límite: 0C, bajo cero, y saturación."""
    
    sb = Scoreboard(dut._log)
    dut._log.info("=" * 70)
    dut._log.info("  TEST 06: Condiciones de Borde (0C, Sub-cero, Saturación)")
    dut._log.info("=" * 70)
    
    await reset_dut(dut)
    set_sw_display_mode(dut, mode=1)
    
    i2c_bfm = I2cSlaveBfm(dut, dut._log)
    bfm_task = cocotb.start_soon(i2c_bfm.run())
    
    await wait_sample_cycles(dut, n_samples=4)
    
    # --- Caso 1: ADC = OFFSET (debería dar exactamente 0C) ---
    dut._log.info("  Caso 1: ADC = OFFSET_COUNTS (0C exacto)")
    i2c_bfm.set_adc_value(OFFSET_COUNTS)
    await wait_sample_cycles(dut, n_samples=20)
    
    try:
        temp_q88 = int(dut.o_obs_temp_kalman.value.signed_integer)
        temp_c = temp_q88 / 256.0
        sb.check("T=0C (ADC=OFFSET)",
                 temp_c < 3.0,  # Kalman converge lentamente desde 25C inicial
                 f"T={temp_c:.2f}C",
                 f"T={temp_c:.2f}C (esperado <3C)")
    except Exception as e:
        sb.check("T=0C", False, "", f"Error: {e}")
    
    # --- Caso 2: ADC < OFFSET (sub-cero, saturación a T_MIN) ---
    dut._log.info("  Caso 2: ADC < OFFSET (sub-cero -> clamp a 0C)")
    i2c_bfm.set_adc_value(OFFSET_COUNTS - 500)  # Debajo del offset
    await wait_sample_cycles(dut, n_samples=15)
    
    try:
        temp_lin_q88 = int(dut.o_obs_temp_linear.value.signed_integer)
        sb.check("Linearizer clamp sub-cero",
                 temp_lin_q88 == 0,
                 f"o_temp_q88=0 (clamp correcto)",
                 f"o_temp_q88={temp_lin_q88} (esperado 0)")
    except Exception as e:
        sb.check("Linearizer clamp", False, "", f"Error: {e}")
    
    # --- Caso 3: ADC muy alto (saturación T_MAX) ---
    dut._log.info("  Caso 3: ADC muy alto (saturación superior)")
    i2c_bfm.set_adc_value(32000)  # Valor muy alto -> T >> 127C
    await wait_sample_cycles(dut, n_samples=20)
    
    try:
        temp_lin_q88 = int(dut.o_obs_temp_linear.value.signed_integer)
        sb.check("Linearizer saturación superior",
                 temp_lin_q88 <= 32767,
                 f"o_temp_q88={temp_lin_q88} (dentro de rango signed 16-bit)",
                 f"o_temp_q88={temp_lin_q88} (overflow!)")
    except Exception as e:
        sb.check("Linearizer saturación", False, "", f"Error: {e}")
    
    i2c_bfm.stop()
    assert sb.summary(), "Test 06 falló"
