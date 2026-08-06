# Informe Especializado: Microelectrónica y Diseño RTL SystemVerilog

## 1. Arquitectura de Hardware Concurrente en FPGA
Target: **Intel MAX 10 (10M08SCE144C8G)** operando a $50\,\text{MHz}$ ($20\,\text{ns}$ período).

### 1.1 Mapeo de Recursos y Uso de Chip
- **Logic Elements (LEs / LUTs):** ~1,600 LUTs (< 20% de la capacidad total del dispositivo).
- **Registers (FFs):** ~600 FFs.
- **Embedded DSP Blocks:** 12 DSPs de 9x9 bits (utilizados para las multiplicaciones IIR y FOPID).
- **Dominio de Reloj:** Reloj global único a $50\,\text{MHz}$ sincronizado mediante `i_clk_50mhz`.

---

## 2. Formatos Numéricos de Punto Fijo
Para evitar la latencia y complejidad de la aritmética en coma flotante (IEEE-754), el sistema adopta dos formatos principales:

1. **Q8.8 (16 bits con signo):**
   - Rango: $[-128.0, 127.996]$
   - Resolución: $1 / 256 \approx 0.003906$
   - Usado en: Medición de caudal calibrado (`w_flow_cal`), Error de flujo, Coeficientes difusos.
2. **Q16.16 (32 bits con signo):**
   - Rango: $[-32768.0, 32767.999]$
   - Resolución: $1 / 65536 \approx 0.000015$
   - Usado en: Filtro de Kalman (`kalman_temp.sv`) para mantener la convergencia de la covarianza sin perder resolución por redondeo.

---

## 3. Descripción de Módulos RTL y Sincronismo
- **`caudal_system_top.sv`:** Top-level con asignaciones explícitas de pines (3.3-V LVTTL).
- **`freq_counter.sv`:** Contador síncrono de pulsos por ventana de tiempo habilitado por flanco.
- **`i2c_master.sv`:** Máquina de estados finita (FSM) de 4 estados (IDLE, START, DATA, STOP) con generador de reloj I2C a $100\,\text{kHz}$.
- **`uart_tx.sv`:** Registro de desplazamiento accionado por un contador divisor de baudio ($50\,\text{MHz} / 115200 \approx 434$ ticks por bit). Transmite trama de 15 bytes con cálculo hardware de CRC-8 MAXIM.
