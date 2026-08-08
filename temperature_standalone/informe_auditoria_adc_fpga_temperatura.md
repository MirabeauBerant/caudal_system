# Informe de Auditoría — Cadena ADC → FPGA → TX de Temperatura
**Proyecto:** caudal_system (Fuzzy-FOPID, Intel MAX10)
**Repositorio:** github.com/MirabeauBerant/caudal_system
**Commit auditado:** `c33f424` (rama `main`)
**Alcance:** `rtl/ads1115_ctrl.sv`, `rtl/i2c_master.sv`, `rtl/pt100_linearizer.sv`, `rtl/kalman_temp.sv`, `rtl/uart_tx.sv`, `rtl/caudal_system_top.sv`, `temperature_standalone/temp_only_top.sv`, y contraste contra `docs/pt100_adaptation.md` e `docs/informe_especializado_pt100_metrologia.md`.

---

## 1. Resumen ejecutivo

El protocolo de comunicación de bajo nivel (I2C bit-a-bit y trama UART) está **bien implementado**: START/STOP/ACK/NACK, timing, y el framing de 15 bytes con CRC-8/MAXIM pasan la revisión sin defectos. El síntoma que reportas ("problemas de comunicación ADC-FPGA-TX") **no es un problema de protocolo**, es un problema de **aritmética de calibración**: los números que salen del pipeline no corresponden a la temperatura real, lo cual se siente exactamente como si algo no estuviera "hablando bien".

| # | Hallazgo | Severidad | Archivo(s) |
|---|----------|-----------|------------|
| 1 | Dos modelos de calibración PT100 incompatibles conviven en el código | 🔴 Alta | `pt100_linearizer.sv`, `caudal_system_top.sv`, `temp_only_top.sv` |
| 2 | Error de redondeo en `SCALE_NUM` del modelo "oficial" (~2.4%) | 🟠 Media | `pt100_linearizer.sv`, `informe_especializado_pt100_metrologia.md` |
| 3 | ACK/NACK del ADS1115 recibido pero nunca verificado | 🟡 Baja (robustez) | `ads1115_ctrl.sv` |

Módulos revisados y **verificados sin defectos**: `i2c_master.sv`, `kalman_temp.sv`, `uart_tx.sv`, FSM de armado de paquete en `caudal_system_top.sv`, consistencia de `I2C_SCL_FREQ` entre ambos top-level.

---

## 2. Hallazgo 1 — Conflicto de calibración PT100 (🔴 Alta)

### 2.1 Lo que dice el código

`caudal_system_top.sv:381-386` y `temp_only_top.sv:106-111` instancian `pt100_linearizer` así:

```systemverilog
pt100_linearizer #(
  .OFFSET_COUNTS (32'sd5333),   // 1.00V = 0°C (rango −20°C a +80°C)
  .SCALE_NUM     (983),         // 0.96 en Q8.8 × 1024
  .SCALE_SHIFT   (10),
  .T_MIN_Q88     (-16'sd5120),  // −20.00 °C
  .T_MAX_Q88     (16'sd20480)   // +80.00 °C
)
```

Esto implica un sensor cuya salida es **0 V a −20 °C y 5 V a +80 °C** (pendiente 20 °C/V) — el perfil típico de un transmisor 4-20 mA industrial acondicionado a 0-5 V.

### 2.2 Lo que dicen tus propios documentos

`docs/informe_especializado_pt100_metrologia.md` y los comentarios del propio módulo `pt100_linearizer.sv` (líneas 11-25) describen la placa PT100+INA122+Wheatstone real (la de `original_design/`, caracterizada con Callendar-Van Dusen):

```
V_offset ampli = 0.144 V
V_read @ 0°C   = 0.684 V   → OFFSET_COUNTS = 3648
V_read @ 100°C = 3.234 V   (span 2.55 V, pendiente 39.216 °C/V)
```

Son **dos sensores físicos distintos**. `git log` confirma que `caudal_system_top.sv` nunca usó el modelo de 3648/1882 — desde el primer commit que introdujo esas líneas ya tenía 5333/983. Es decir, no es una regresión reciente: el RTL y la documentación metrológica llevan describiendo hardware distinto desde el origen.

### 2.3 Impacto cuantificado (si el hardware real es la placa PT100+INA122)

Si conectas la placa PT100+INA122 real pero el RTL sigue calibrado para el transmisor industrial, así es como se ve la salida:

| Temperatura real | V_read real | Cuentas ADC | Temperatura mostrada (config. actual) | Error |
|---|---|---|---|---|
| 0 °C | 0.684 V | 3648 | **−6.32 °C** | −6.3 °C |
| 50 °C | 1.959 V | 10448 | **19.18 °C** | −30.8 °C |
| 100 °C | 3.234 V | 17248 | **44.68 °C** | −55.3 °C |

La pendiente efectiva queda comprimida a la mitad (0.96 vs. la ideal 1.88 en unidades Q8.8/cuenta), y encima desplazada. Un cambio real de 100 °C se lee como ~51 °C de cambio. Esto explica perfectamente la sensación de "algo no está bien conectado" sin que exista ningún bit perdido en el bus.

### 2.4 Acción requerida

**No puedo resolver esto solo con el código — necesito que confirmes cuál placa está físicamente conectada ahora mismo:**
- Si es la PT100+INA122 original → usar el modelo 3648/1882 (con la corrección del Hallazgo 2).
- Si ya migraste al transmisor industrial de `transmisor industrial pt100/` → los valores 5333/983 podrían ser correctos, pero recomiendo verificarlos contra el datasheet del transmisor específico (el supuesto "1.00 V = 0 °C" no es el escalado estándar de un lazo 4-20 mA con resistencia de sensado de 250 Ω, donde normalmente 1 V correspondería al extremo inferior del rango, no al punto de 0 °C).

La forma más rápida de zanjarlo sin ambigüedad: mete el sensor en agua con hielo (0 °C real) y compara la cuenta ADC cruda (`o_adc_raw`, visible por switch en `temp_only_top.sv`) contra 3648 vs. 5333.

---

## 3. Hallazgo 2 — Error de redondeo en `SCALE_NUM` (🟠 Media, ~2.4%)

Independiente del Hallazgo 1: **incluso el modelo "oficial" documentado tiene un error aritmético**.

**La lógica, en cristiano:** quieres convertir "cuentas de ADC" a "grados Celsius × 256" (formato Q8.8) multiplicando por un factor de escala. Como el FPGA no tiene punto flotante, ese factor se representa como una fracción entera: `SCALE_NUM / 2^SCALE_SHIFT`. Con `SCALE_SHIFT=10`, el denominador es 1024 (no 1000) porque el código hace un *shift* de bits (`>>> 10`), y un shift de bits siempre divide entre una potencia de 2.

El factor ideal se calcula así:
```
1 LSB del ADS1115 (PGA ±6.144V) = 6.144 / 32768 = 0.0001875 V
Pendiente PT100+INA122          = 100°C / 2.55V  = 39.2157 °C/V
Factor ideal = 0.0001875 × 39.2157 × 256 (Q8.8) = 1.8824
```

Para representar 1.8824 como fracción sobre 1024: `1.8824 × 1024 = 1927.7 ≈ 1928`.

Pero el código (y el informe de metrología) usan **`SCALE_NUM = 1882`** — que son literalmente los dígitos decimales de "1.882" pegados como si el denominador fuera 1000, no 1024. El resultado: `1882/1024 = 1.838`, un **2.4% por debajo** del valor correcto.

| Temperatura real | Mostrada con SCALE_NUM=1882 (actual) | Mostrada con SCALE_NUM=1928 (corregido) |
|---|---|---|
| 100 °C | 97.64 °C | 100.02 °C |

Esto también invalida el número de incertidumbre GUM que reportas en tu informe especializado (±0.184 °C) — ese presupuesto de incertidumbre asumía un modelo sin sesgo sistemático, y aquí hay un sesgo de ~2.4 °C a fondo de escala que hay que recalcular tras el fix.

### Parche sugerido (si confirmas que la placa PT100+INA122 es la actual)

```systemverilog
pt100_linearizer #(
  .OFFSET_COUNTS (32'sd3648),
  .SCALE_NUM     (1928),        // corregido: era 1882
  .SCALE_SHIFT   (10),
  .T_MIN_Q88     (16'sd0),      // 0.00 °C — AJUSTAR clamps, ya no son −20/+80
  .T_MAX_Q88     (16'sd25600)   // 100.00 °C
)
```

⚠️ Nota importante: si solo cambias `OFFSET_COUNTS`/`SCALE_NUM` pero dejas los clamps viejos (`T_MIN_Q88=-5120`, `T_MAX_Q88=20480`, heredados del modelo −20/+80°C), vas a recortar silenciosamente cualquier lectura por encima de 80 °C real. Hay que cambiar los tres parámetros juntos.

---

## 4. Hallazgo 3 — ACK/NACK del ADS1115 ignorado (🟡 Baja, robustez)

`ads1115_ctrl.sv` declara y conecta `i_i2c_ack` (línea 31), pero el FSM nunca lo lee — ni en `ST_WAIT_I2C` ni en ningún otro estado. Confirmado con `grep`: la señal solo aparece en la declaración del puerto.

**Consecuencia práctica:** si el ADS1115 no responde (dirección I2C incorrecta, pin ADDR mal puenteado, cable SDA/SCL suelto, sensor desconectado), el maestro I2C completa igual la secuencia de bits (el bus simplemente flota en 1 por los pull-ups), y `ads1115_ctrl` sigue adelante como si nada, entregando `o_valid=1` con basura. No hay ningún estado de error ni timeout.

No es la causa del problema que reportaste hoy, pero es el tipo de fallo silencioso que te va a morder el día que un cable se suelte en campo (Cusco, exteriores, vibración) y el sistema siga "funcionando" con lecturas inventadas.

**Recomendación:** en `ST_WAIT_I2C`, cuando `r_st_next` corresponde a una escritura (INIT/PTR), verificar `i_i2c_ack==1'b0` antes de avanzar; si es NACK, transicionar a un estado `ST_ERROR` que reintente o levante un flag `o_i2c_fault` hacia el top-level (podrías conectarlo al LED de ALERT que ya existe en `led_status.sv`).

---

## 5. Módulos verificados SIN defectos

Para que quede constancia de qué sí se revisó a fondo y pasó:

- **`i2c_master.sv`** — FSM de 22 estados, START/STOP/ACK/MACK/NACK correctos, timing de cuarto-de-período bien derivado, salidas open-drain (`1'bz`/`1'b0`) correctas para bus I2C real.
- **`kalman_temp.sv`** — filtro de Kalman 1D en Q16.16, con extensión de signo explícita y redondeo correcto en la conversión Q16.16→Q8.8 (`+128` antes del bit-slice `[23:8]`). Coincide con la corrección que ya registra `rtl/context.md` de una sesión anterior.
- **`uart_tx.sv`** — FSM 8N1 estándar, LSB-first, registro de salida glitch-free.
- **FSM de armado de paquete (15 bytes + CRC-8/MAXIM)** en `caudal_system_top.sv:469-600` — handshake `U_IDLE→U_SEND→U_WAIT→U_WAIT_DONE` correcto, CRC calculado sobre los 14 bytes correctos.
- **`I2C_SCL_FREQ`** — consistente (100 kHz) entre `caudal_system_top.sv` y `temp_only_top.sv`; el bug histórico mencionado en `rtl/context.md` ("I2C_SCL_FREQ sim vs rtl") no está presente en el estado actual.

---

## 6. Plan de acción propuesto

**Objetivo inmediato:** cerrar los Hallazgos 1 y 2 antes de generar cualquier resultado publicable de temperatura, porque afectan directamente el presupuesto de incertidumbre GUM de tu paper.

1. **Confirmar hardware físico** (placa PT100+INA122 vs. transmisor industrial) con una medición directa de `o_adc_raw` en hielo fundente.
2. **Aplicar el parche de calibración** correspondiente (arriba) en los dos archivos (`caudal_system_top.sv` y `temp_only_top.sv`).
3. **Validar en software puro con cocotb** (tu Nivel 1 de V&V, sin hardware): inyectar cuentas ADC correspondientes a 0 °C y 100 °C conocidos vía mock, y verificar que `w_temp_kalman` converge al valor esperado dentro de ±0.1 °C.
4. **Recalcular la incertidumbre GUM** del informe de metrología con la constante corregida.
5. (Opcional, mejora de robustez) Implementar el chequeo de ACK del Hallazgo 3 antes de la campaña de validación gravimétrica en campo.

Puedo aplicar el parche del punto 2 y correr el punto 3 con `sim/run_cocotb_sim.py` ahora mismo si me confirmas qué placa está conectada — así sales de esta sesión con el bug cerrado y no solo diagnosticado.
