//=============================================================================
// fuzzy_pkg.sv — Paquete global para el controlador difuso Takagi-Sugeno
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Define constantes, tipos y parámetros de aritmética en punto fijo
//   para el motor difuso completo. Todos los módulos (fuzzifier,
//   rule_base, defuzzifier) importan este paquete para garantizar
//   coherencia en anchos de bus y breakpoints de membresía.
//
// Aritmética:
//   - Entradas crisp:  Punto fijo con signo (signed Q8.8)
//   - Grados de membresía: 8 bits unsigned [0..255] donde 255 = 1.0
//   - Salidas Takagi-Sugeno: signed 16 bits
//
// Convención de nombres:
//   ERR_* — Conjuntos del error de flujo (NB, NS, ZE, PS, PB)
//   DRV_* — Conjuntos de la derivada (NEG, ZERO, POS)
//   TS_*  — Consecuentes Takagi-Sugeno
//=============================================================================

package fuzzy_pkg;

  // ═══════════════════════════════════════════════════════════════════════
  //  PARÁMETROS GLOBALES DE ARITMÉTICA
  // ═══════════════════════════════════════════════════════════════════════

  // Ancho de las entradas crisp (error y derivada) en punto fijo Q8.8 signed.
  // Q8.8 = 8 bits enteros + 8 bits fraccionarios = 16 bits totales.
  // Rango representable: [-128.0, +127.996] con resolución de 1/256 ≈ 0.0039.
  localparam int INPUT_WIDTH  = 16;

  // Ancho de los grados de membresía μ (unsigned, 0..255 → 0.0..1.0).
  // 8 bits proporcionan resolución de 1/255 ≈ 0.4% por nivel de membresía.
  localparam int MU_WIDTH     = 8;

  // Ancho de la salida de corrección difusa (signed Q8.8).
  // Mismo formato que las entradas para coherencia del lazo de control.
  localparam int OUTPUT_WIDTH = 16;

  // Valor máximo del grado de membresía: 255 = pertenencia total (μ = 1.0).
  // Se usa como factor de escala en el cálculo del fuzzificador.
  localparam logic [MU_WIDTH-1:0] MU_MAX = 8'hFF;


  // ═══════════════════════════════════════════════════════════════════════
  //  CONJUNTOS DIFUSOS — Error de Flujo (ΔQ = Q_setpoint − Q_medido)
  // ═══════════════════════════════════════════════════════════════════════
  //
  //  5 conjuntos triangulares simétricos que particionan el dominio del error:
  //    NB (Negativo Grande)  — caudal muy por encima del setpoint
  //    NS (Negativo Pequeño) — caudal ligeramente por encima
  //    ZE (Cero)             — caudal en el objetivo
  //    PS (Positivo Pequeño) — caudal ligeramente por debajo
  //    PB (Positivo Grande)  — caudal muy por debajo del setpoint
  //
  //  Dominio práctico: ±30.0 L/min de desviación respecto al setpoint.
  //  En Q8.8: ±30 × 256 = ±7680.
  //  5 conjuntos espaciados a ~12 L/min (3072 Q8.8) entre centros.

  // Número de conjuntos difusos para la variable "Error de Flujo".
  localparam int NUM_SETS_ERROR = 5;

  // Enumeración de índices para los conjuntos de error (mejora legibilidad del código).
  typedef enum logic [2:0] {
    ERR_NB = 3'd0,                         // Negativo Big:   error grande negativo
    ERR_NS = 3'd1,                         // Negativo Small: error pequeño negativo
    ERR_ZE = 3'd2,                         // Zero:           error nulo (en objetivo)
    ERR_PS = 3'd3,                         // Positivo Small: error pequeño positivo
    ERR_PB = 3'd4                          // Positivo Big:   error grande positivo
  } error_set_e;

  // Breakpoints de funciones de membresía triangulares para el Error.
  // Cada triángulo se define por 3 puntos: {left, center, right}.
  // VALORES EN Q8.8: auto_calibrator produce error = signed(setpoint) - signed(flow_raw)
  // donde ambos están en Q8.8 (ej: 10.0 L/min = 2560).
  //
  // Diseño: 5 conjuntos cubriendo ±30 L/min con solapamiento de 50%.
  //   NB center = -18 L/min = -4608 Q8.8
  //   NS center =  -6 L/min = -1536 Q8.8
  //   ZE center =   0 L/min =     0 Q8.8
  //   PS center =  +6 L/min = +1536 Q8.8
  //   PB center = +18 L/min = +4608 Q8.8
  //   Ancho de cada triángulo: 24 L/min = 6144 Q8.8 (soporte L→R)
  typedef logic signed [INPUT_WIDTH-1:0] bp_error_t [NUM_SETS_ERROR][3];
  localparam bp_error_t ERR_BP = '{
    // NB: Triángulo [-30, -18, -6] L/min → [-7680, -4608, -1536] Q8.8
    '{-16'sd7680, -16'sd4608, -16'sd1536},
    // NS: Triángulo [-18, -6, 0] L/min → [-4608, -1536, 0] Q8.8
    '{-16'sd4608, -16'sd1536,  16'sd0},
    // ZE: Triángulo [-6, 0, +6] L/min → [-1536, 0, +1536] Q8.8
    '{-16'sd1536,  16'sd0,     16'sd1536},
    // PS: Triángulo [0, +6, +18] L/min → [0, +1536, +4608] Q8.8
    '{ 16'sd0,    16'sd1536,   16'sd4608},
    // PB: Triángulo [+6, +18, +30] L/min → [+1536, +4608, +7680] Q8.8
    '{ 16'sd1536, 16'sd4608,   16'sd7680}
  };


  // ═══════════════════════════════════════════════════════════════════════
  //  CONJUNTOS DIFUSOS — Derivada del Caudal (dQ/dt)
  // ═══════════════════════════════════════════════════════════════════════
  //
  //  3 conjuntos triangulares que caracterizan la tasa de cambio del caudal.
  //  La derivada del freq_counter es signed Hz/s (diferencia entre muestras a 1 Hz).
  //  Rango práctico: ±16 Hz/s → en Q8.8 directo (derivada ya escalada).
  //
  //  NOTA: i_deriv viene del freq_counter como signed 16-bit en Hz/s (no Q8.8).
  //  Los breakpoints se definen en las mismas unidades enteras que produce
  //  el freq_counter para mantener coherencia (freq_counter.o_deriv es signed int).

  // Número de conjuntos difusos para la variable "Derivada del Caudal".
  localparam int NUM_SETS_DERIV = 3;

  // Enumeración de índices para los conjuntos de derivada.
  typedef enum logic [1:0] {
    DRV_NEG  = 2'd0,                       // Negativa: flujo decreciendo
    DRV_ZERO = 2'd1,                       // Zero: flujo estable
    DRV_POS  = 2'd2                        // Positiva: flujo creciendo
  } deriv_set_e;

  // Breakpoints derivada: freq_counter.o_deriv es signed Hz/s.
  // Rango práctico YF-S201: ±16 Hz/s para cambios normales.
  // Ancho triángulo: 32 Hz/s (soporte L→R), centros en -16, 0, +16.
  typedef logic signed [INPUT_WIDTH-1:0] bp_deriv_t [NUM_SETS_DERIV][3];
  localparam bp_deriv_t DRV_BP = '{
    // NEG: Triángulo [-32, -16, 0] Hz/s — derivada negativa (flujo disminuye)
    '{-16'sd32, -16'sd16,  16'sd0},
    // ZERO: Triángulo [-16, 0, +16] Hz/s — derivada nula (flujo estable)
    '{-16'sd16,  16'sd0,   16'sd16},
    // POS: Triángulo [0, +16, +32] Hz/s — derivada positiva (flujo aumenta)
    '{ 16'sd0,   16'sd16,  16'sd32}
  };


  // ═══════════════════════════════════════════════════════════════════════
  //  REGLAS DIFUSAS — Matriz 5×3 Takagi-Sugeno de Primer Orden
  // ═══════════════════════════════════════════════════════════════════════
  //
  //  15 reglas (5 error × 3 derivada) con consecuentes constantes (orden 0).
  //  Cada consecuente es un valor de corrección signed que se suma al caudal.
  //
  //  Convención de signos:
  //    Positivo = incrementar caudal medido (compensar lectura baja)
  //    Negativo = decrementar caudal medido (compensar lectura alta)
  //
  //  Tabla de consecuentes:
  //           dQ/dt:   NEG     ZERO     POS
  //  Error NB:       +50      +40      +25     ← Caudal muy bajo → corrección grande
  //  Error NS:       +25      +15       0      ← Caudal bajo → corrección moderada
  //  Error ZE:       +10        0      -10     ← En objetivo → corrección mínima
  //  Error PS:         0      -15      -25     ← Caudal alto → corrección inversa
  //  Error PB:       -25      -40      -50     ← Caudal muy alto → corrección grande inversa

  // Número total de reglas: 5 conjuntos de error × 3 de derivada = 15.
  localparam int NUM_RULES = NUM_SETS_ERROR * NUM_SETS_DERIV;

  // Matriz de consecuentes Takagi-Sugeno (constantes, primer orden simplificado).
  // Los valores representan la corrección en unidades de caudal a aplicar.
  typedef logic signed [OUTPUT_WIDTH-1:0] ts_conseq_t [NUM_SETS_ERROR][NUM_SETS_DERIV];
  localparam ts_conseq_t TS_CONSEQUENT = '{
    // Error NB ×  {NEG,    ZERO,    POS} (Caudal muy alto -> corrección negativa)
    '{-16'sd50, -16'sd40, -16'sd25},       // NB: corrección negativa fuerte (caudal muy alto)
    // Error NS
    '{-16'sd25, -16'sd15,  16'sd0},        // NS: corrección negativa moderada
    // Error ZE
    '{-16'sd10,  16'sd0,   16'sd10},       // ZE: corrección nula en centro (equilibrio)
    // Error PS
    '{ 16'sd0,   16'sd15,  16'sd25},       // PS: corrección positiva moderada
    // Error PB
    '{ 16'sd25,  16'sd40,  16'sd50}        // PB: corrección positiva fuerte (caudal muy bajo)
  };

  // Consecuentes para variación de Kp (Q8.8)
  localparam ts_conseq_t TS_CONSEQUENT_KP = '{
    '{-16'sd128, -16'sd102, -16'sd64 },    // NB
    '{-16'sd64,  -16'sd38,   16'sd0  },    // NS
    '{-16'sd26,   16'sd0,    16'sd26 },    // ZE
    '{ 16'sd0,    16'sd38,   16'sd64 },    // PS
    '{ 16'sd64,   16'sd102,  16'sd128}     // PB
  };

  // Consecuentes para variación de Ki (Q8.8)
  localparam ts_conseq_t TS_CONSEQUENT_KI = '{
    '{-16'sd77,  -16'sd51,  -16'sd26 },    // NB
    '{-16'sd38,  -16'sd20,   16'sd0  },    // NS
    '{-16'sd13,   16'sd0,    16'sd13 },    // ZE
    '{ 16'sd0,    16'sd20,   16'sd38 },    // PS
    '{ 16'sd26,   16'sd51,   16'sd77 }     // PB
  };

  // Consecuentes para variación de Kd (Q8.8)
  localparam ts_conseq_t TS_CONSEQUENT_KD = '{
    '{-16'sd38,  -16'sd26,  -16'sd13 },    // NB
    '{-16'sd20,  -16'sd10,   16'sd0  },    // NS
    '{-16'sd5,    16'sd0,    16'sd5  },    // ZE
    '{ 16'sd0,    16'sd10,   16'sd20 },    // PS
    '{ 16'sd13,   16'sd26,   16'sd38 }     // PB
  };


  // ═══════════════════════════════════════════════════════════════════════
  //  TIPOS DE DATOS COMPUESTOS (para módulos que requieren agrupación)
  // ═══════════════════════════════════════════════════════════════════════

  // Vector de grados de membresía del Error (5 conjuntos, 8 bits cada uno).
  typedef logic [MU_WIDTH-1:0] mu_error_t [NUM_SETS_ERROR];

  // Vector de grados de membresía de la Derivada (3 conjuntos, 8 bits cada uno).
  typedef logic [MU_WIDTH-1:0] mu_deriv_t [NUM_SETS_DERIV];

  // Estructura empaquetada de resultado de una regla individual.
  // Agrupa la fuerza de activación con su consecuente para pasar como unidad.
  typedef struct packed {
    logic [MU_WIDTH-1:0]            firing_strength;   // min(μ_err, μ_drv): fuerza de la regla
    logic signed [OUTPUT_WIDTH-1:0] consequent;        // z_i: valor de corrección T-S
  } rule_result_t;

endpackage : fuzzy_pkg
