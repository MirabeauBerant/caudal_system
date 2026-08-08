#=============================================================================
# test_temp_uart_top.py — Testbench Cocotb: Verificación UART TX de Temperatura
#
# Proyecto : Caudalímetro Difuso Embebido en FPGA
# Objetivo : Verificar la transmisión UART TX de temperatura en caudal_system_top,
#            decodificar paquetes seriales v3 (15 bytes) y diagnosticar por qué
#            la temperatura pudiera resultar constante ante cambios de voltaje.
#=============================================================================
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, FallingEdge
import logging

CLK_PERIOD_NS = 20  # 50 MHz sim clock -> 20 ns
BAUD_RATE = 115200
# En RTL con CLK_FREQ = 5_000_000: BIT_TICKS = 5_000_000 / 115200 = 43 ciclos de reloj por bit
BIT_PERIOD_NS = 43 * CLK_PERIOD_NS  # 860 ns por bit exactos en RTL

# -----------------------------------------------------------------------------
# Receptores BFM de I2C y UART
# -----------------------------------------------------------------------------

class I2cSlaveBfm:
    """BFM de esclavo ADS1115 en dirección 0x48."""
    def __init__(self, dut, log):
        self.dut = dut
        self.log = log
        self.sda = dut.o_obs_sda
        self.scl = dut.o_obs_scl
        self.adc_value = 5333  # Valor inicial ADC (0°C con offset=5333)
        self.running = False

    def set_adc_value(self, val):
        self.adc_value = val & 0xFFFF
        self.log.info(f"[I2C BFM] Nuevo valor ADC inyectado: {val} (0x{val & 0xFFFF:04X})")

    async def run(self):
        self.running = True
        while self.running:
            try:
                await self._wait_start()
                await self._handle_transaction()
            except Exception as e:
                await Timer(CLK_PERIOD_NS * 10, unit="ns")

    def stop(self):
        self.running = False

    async def _wait_start(self):
        while self.running:
            await FallingEdge(self.sda)
            try:
                scl = int(self.scl.value)
            except ValueError:
                scl = 1
            if scl == 1:
                return

    async def _handle_transaction(self):
        addr_byte = await self._read_byte()
        addr_7bit = (addr_byte >> 1) & 0x7F
        is_read   = addr_byte & 0x01

        if addr_7bit != 0x48:
            await self._send_nack()
            return

        await self._send_ack()

        if is_read:
            msb = (self.adc_value >> 8) & 0xFF
            lsb = self.adc_value & 0xFF
            await self._write_byte(msb)
            await self._read_ack()
            await self._write_byte(lsb)
            await self._read_ack()
        else:
            while True:
                data = await self._read_byte_or_stop()
                if data is None:
                    return
                await self._send_ack()

    async def _read_byte(self):
        val = 0
        for _ in range(8):
            await RisingEdge(self.scl)
            try:
                sda = int(self.sda.value)
            except ValueError:
                sda = 1
            val = (val << 1) | sda
            await FallingEdge(self.scl)
        return val

    async def _read_byte_or_stop(self):
        val = 0
        for b in range(8):
            await RisingEdge(self.scl)
            try:
                sda = int(self.sda.value)
            except ValueError:
                sda = 1
            val = (val << 1) | sda
            if b < 7:
                await FallingEdge(self.scl)
        await FallingEdge(self.scl)
        return val

    async def _write_byte(self, byte_val):
        for bit_idx in range(7, -1, -1):
            await FallingEdge(self.scl)
            bit = (byte_val >> bit_idx) & 1
            self.dut.tb_sda_drv.value = 0 if bit == 0 else 1
            await RisingEdge(self.scl)
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 1

    async def _send_ack(self):
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 0
        await RisingEdge(self.scl)
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 1

    async def _send_nack(self):
        await FallingEdge(self.scl)
        self.dut.tb_sda_drv.value = 1
        await RisingEdge(self.scl)
        await FallingEdge(self.scl)

    async def _read_ack(self):
        await RisingEdge(self.scl)
        try:
            ack = int(self.sda.value)
        except ValueError:
            ack = 1
        await FallingEdge(self.scl)
        return ack


class UartRxMonitor:
    """Monitor decodificador de tramas UART 8N1 a 115200 baudios."""
    def __init__(self, dut, log):
        self.dut = dut
        self.log = log
        self.rx_pin = dut.o_uart_tx
        self.received_bytes = []
        self.packets = []
        self.running = False

    async def run(self):
        self.running = True
        while self.running:
            # Esperar flanco descendente (Start bit = 0)
            await FallingEdge(self.rx_pin)
            # Esperar mitad del bit de inicio (4340 ns)
            await Timer(BIT_PERIOD_NS // 2, unit="ns")
            
            # Verificar que sigue en 0 (start bit válido)
            if int(self.rx_pin.value) != 0:
                continue

            # Leer 8 bits de datos (LSB primero)
            byte_val = 0
            for i in range(8):
                await Timer(BIT_PERIOD_NS, unit="ns")
                bit = int(self.rx_pin.value)
                byte_val |= (bit << i)

            # Esperar bit de parada
            await Timer(BIT_PERIOD_NS, unit="ns")
            
            self.received_bytes.append(byte_val)
            self.log.info(f"[UART RX] Byte recibido: 0x{byte_val:02X} ({byte_val})")
            
            # Buscar cabecera 0xAA y decodificar paquete v3 de 15 bytes
            self._try_parse_packet()

    def _try_parse_packet(self):
        while len(self.received_bytes) >= 15:
            if self.received_bytes[0] == 0xAA:
                pkt = self.received_bytes[:15]
                self.received_bytes = self.received_bytes[15:]
                
                flow_cal = (pkt[1] << 8) | pkt[2]
                kp_eff   = (pkt[3] << 8) | pkt[4]
                ki_eff   = (pkt[5] << 8) | pkt[6]
                kd_eff   = (pkt[7] << 8) | pkt[8]
                fopid_u  = (pkt[9] << 8) | pkt[10]
                temp_raw = (pkt[11] << 8) | pkt[12]
                
                # Convertir temp_raw a signed 16-bit
                if temp_raw & 0x8000:
                    temp_signed = temp_raw - 65536
                else:
                    temp_signed = temp_raw
                
                temp_c = temp_signed / 256.0
                status = pkt[13]
                crc    = pkt[14]

                parsed = {
                    'flow_cal': flow_cal / 256.0,
                    'temp_c': temp_c,
                    'temp_raw_q88': temp_signed,
                    'status': status,
                    'crc': crc,
                    'pkt_hex': [f"0x{b:02X}" for b in pkt]
                }
                self.packets.append(parsed)
                self.log.info(f"[UART RX PACKET V3] Flow={parsed['flow_cal']:.2f} L/min | "
                              f"Temp={parsed['temp_c']:.2f} °C (Q8.8=0x{temp_raw:04X}) | "
                              f"Status=0x{status:02X} | CRC=0x{crc:02X}")
            else:
                # Si no es cabecera, descartar 1 byte y continuar alineación
                self.received_bytes.pop(0)

    def stop(self):
        self.running = False


# -----------------------------------------------------------------------------
# TEST CASOS
# -----------------------------------------------------------------------------

@cocotb.test()
async def test_temp_uart_transmission(dut):
    """Verifica que los cambios de voltaje/ADC en I2C alteren la salida de UART TX."""
    log = dut._log
    log.info("=" * 70)
    log.info("  VERIFICACION DE TRANSMISION UART TX DE TEMPERATURA")
    log.info("=" * 70)

    # Reset
    cocotb.start_soon(Clock(dut.i_clk_50mhz, CLK_PERIOD_NS, unit="ns").start())
    dut.i_rst_n.value = 0
    dut.i_sensor.value = 0
    dut.i_sw.value = 0b1111
    dut.i_uart_rx.value = 1
    dut.tb_sda_drv.value = 1
    dut.tb_scl_drv.value = 1
    await Timer(CLK_PERIOD_NS * 100, unit="ns")
    dut.i_rst_n.value = 1
    await Timer(CLK_PERIOD_NS * 100, unit="ns")

    # Iniciar BFM de I2C y Monitor de UART RX
    i2c_bfm = I2cSlaveBfm(dut, log)
    uart_mon = UartRxMonitor(dut, log)

    cocotb.start_soon(i2c_bfm.run())
    cocotb.start_soon(uart_mon.run())

    # 1. Inyectar ADC_RAW = 5333 (Corresponde a 0.0 °C con offset 5333)
    i2c_bfm.set_adc_value(5333)
    
    log.info("Esperando inicialización I2C y primer tick de UART (1 segundo sim)...")
    # Para acelerar la prueba en simulación sin esperar 1 segundo real de 50 MHz (50,000,000 ciclos),
    # avanzamos el tiempo de simulación hasta capturar el primer paquete UART.
    
    # Esperamos 105 ms de simulación (1.05 ticks de 1Hz a 5MHz)
    await Timer(105_000_000, unit="ns")

    assert len(uart_mon.packets) > 0, "No se recibieron paquetes UART en el tiempo esperado"
    p1 = uart_mon.packets[-1]
    log.info(f"Paquete 1 Recibido: Temp = {p1['temp_c']:.2f} °C")

    # 2. Inyectar cambio de voltaje: ADC_RAW = 15000 (~37.7 °C)
    log.info("\n--- CAMBIANDO VOLTAJE / CUENTAS ADC DE 5333 A 15000 ---")
    i2c_bfm.set_adc_value(15000)

    # Esperar 105 ms adicionales para el siguiente tick de UART (1 Hz)
    await Timer(105_000_000, unit="ns")

    assert len(uart_mon.packets) >= 2, "No se recibió el segundo paquete UART tras cambio de ADC"
    p2 = uart_mon.packets[-1]
    log.info(f"Paquete 2 Recibido: Temp = {p2['temp_c']:.2f} °C")

    log.info("=" * 70)
    log.info(f"  RESUMEN DE PRUEBA TELEMETRÍA UART TX:")
    log.info(f"  Paquete Inicial (ADC=5333)  -> Temp TX: {p1['temp_c']:.2f} °C")
    log.info(f"  Paquete Tras Cambio (ADC=15000) -> Temp TX: {p2['temp_c']:.2f} °C")
    log.info("=" * 70)

    # Verificar que el valor en UART TX realmente cambió
    assert p1['temp_c'] != p2['temp_c'], \
        f"ERROR CRITICO: La temperatura transmitida en UART TX permaneció CONSTANTE en {p1['temp_c']:.2f} °C!"

    log.info("[PASS] TRANSMISION UART DE TEMPERATURA RESPONDE CORRECTAMENTE A LOS CAMBIOS DE VOLTAJE/ADC")

    i2c_bfm.stop()
    uart_mon.stop()
