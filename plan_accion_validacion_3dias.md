# Plan de Acción — Validación en 3 Días Hábiles
**Sistema:** caudal_system (Fuzzy-FOPID, Intel MAX10)
**Ventana:** 3 días hábiles, Nivel 1 (cocotb, 100% software)
**Fuera de alcance en esta ventana:** HIL real (Nivel 2/3) — ver nota al final.

---

## ⚠️ Riesgo crítico del plan (léelo antes de empezar)

Todo el Día 1 depende de una decisión que tomamos hace dos turnos y sigue sin confirmar: **¿qué placa PT100 está físicamente conectada ahora?** Si no puedes confirmarlo con una medición rápida (hielo fundente) en la primera hora del Día 1, **no te quedes bloqueado** — sigue con el modelo documentado en `informe_especializado_pt100_metrologia.md` (PT100+INA122, OFFSET=3648) porque es el único de los dos que tiene respaldo metrológico GUM en tus propios informes, y anota la asunción explícitamente en el resumen final. Es reversible después; quedarte parado hoy no lo es.

---

## DÍA 1 — Cerrar deuda técnica + arrancar metrología

### Bloque mañana (bloqueante, hacer primero)
- [ ] Confirmar placa física (hielo fundente, comparar `o_adc_raw` vs. 3648/5333) — *time-box 45 min, si no se logra, aplicar fallback de arriba*
- [ ] Aplicar fix Hallazgo 2: `SCALE_NUM` 1882 → 1928 en `pt100_linearizer.sv`
- [ ] Aplicar fix Hallazgo 1: `OFFSET_COUNTS`/`SCALE_NUM`/clamps `T_MIN_Q88`/`T_MAX_Q88` según el modelo confirmado, en `caudal_system_top.sv` **y** `temp_only_top.sv`
- [ ] Correr los 27 tests existentes como baseline de regresión (`python sim/run_cocotb_sim.py`) — confirmar que nada se rompe con los fixes

### Bloque tarde
- [ ] Gap analysis (Fase 0): clasificar los 27 tests existentes contra las 6 categorías de validación (funcional, metrológica, estadística, control, robustez, benchmark) → matriz de trazabilidad v0
- [ ] Nuevo archivo `sim/cocotb/test_metrology_pt100.py`: linealidad sobre todo el rango 0-100°C (regresión lineal, R², residuales) + repetibilidad (N=30 corridas con ruido inyectado)
- [ ] Lanzar Monte Carlo de incertidumbre GUM en background/overnight (es software puro, puede correr sin supervisión)

**Entregable fin de Día 1:** bugs corregidos, regresión limpia, matriz v0, primer test metrológico corriendo.

---

## DÍA 2 — Desempeño de control + robustez

### Bloque mañana
- [ ] Recoger resultados del Monte Carlo GUM (Día 1) → incertidumbre expandida calculada
- [ ] Nuevo archivo `sim/cocotb/test_control_performance.py` (basado en `test_fopid_closed_loop` existente): extraer tiempo de subida, sobreimpulso, asentamiento, error en estado estable, IAE/ISE/ITAE
  - Alcance reducido por tiempo: **3 setpoints × 2 perturbaciones** (no 5×3 — documentar la reducción como alcance de esta validación, ampliable después)

### Bloque tarde
- [ ] Aplicar fix Hallazgo 3: check de ACK/NACK en `ads1115_ctrl.sv` + estado de error
- [ ] Nuevo archivo `sim/cocotb/test_fault_injection.py`, reutilizando el BFM de I2C que ya existe en `test_temp_display.py`:
  - NACK del ADS1115 (valida el fix recién aplicado)
  - Byte corrupto en trama UART (valida detección CRC-8/MAXIM)
  - Pérdida de flanco del sensor YF-S201
- [ ] Re-correr regresión completa (el fix de ACK puede introducir nuevos estados)

**Entregable fin de Día 2:** tabla de métricas de control + suite de fallos + Hallazgo 3 cerrado.

---

## DÍA 3 — Benchmark comparativo + consolidación

### Bloque mañana
- [ ] **Punto de mayor riesgo de atraso:** benchmark Fuzzy-FOPID vs. PID clásico.
  - Pregunta que necesito que respondas antes de este bloque: **¿ya tienes coeficientes de un PID de referencia (Ziegler-Nichols u otro), o hay que sintonizarlo desde cero?**
  - Si no hay tiempo de sintonizarlo bien: usar un PID con ganancias conservadoras y documentarlo como "línea base no optimizada" — sigue siendo válido para el paper, es mejor que omitir la comparación.
- [ ] Mismo testbench de planta, mismas perturbaciones del Día 2, ambos controladores → tabla comparativa

### Bloque tarde
- [ ] Completar matriz de trazabilidad al 100% (requisito ↔ test ↔ resultado)
- [ ] Generar resumen de resultados en formato para Sección de Validación / Material Suplementario
- [ ] Buffer de 2-3 horas sin asignar — siempre hay algo que se atrasa, resérvalo para eso, no lo llenes de tareas nuevas
- [ ] Checklist go/no-go final: ¿lo crítico para el draft de validación está cerrado?

**Entregable fin de Día 3:** paquete de validación Nivel 1 completo, listo para la sección de Validación del paper.

---

## Lo que queda deliberadamente fuera de esta ventana

| Ítem | Por qué se recorta | Cuándo retomarlo |
|---|---|---|
| HIL real (Nivel 2/3, FPGA física + Arduino) | Requiere banco físico, no es comprimible a horas de simulación | Semana siguiente, o como "trabajo futuro" en el paper |
| Matriz completa de setpoints (5×3) | Prioridad a cobertura de categorías sobre densidad de puntos | Ampliar antes de la sumisión final, no antes del draft |
| Fault injection exhaustivo | Solo 3 casos críticos, no todos los posibles | Ampliar en revisión por pares si un reviewer lo pide |
| Sintonía rigurosa del PID de referencia | Depende de si ya tienes coeficientes (pregunta pendiente) | Día 3 si hay margen, si no, documentar como limitación |

---

## Comandos de referencia

```bash
# Regresión completa
python sim/run_cocotb_sim.py

# Un archivo de test específico
python -m pytest sim/cocotb/test_metrology_pt100.py -v
```

No necesitas instalar nada nuevo — toda la infraestructura de cocotb ya está montada en tu repo.
