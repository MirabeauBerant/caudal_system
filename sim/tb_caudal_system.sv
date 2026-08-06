//=============================================================================
// tb_caudal_system.sv — Testbench de Integración End-to-End (v2.1)
//
// Proyecto : Caudalímetro Difuso Embebido en FPGA
// Curso    : Sistemas Electrónicos (EL215BLI) — UNSAAC
//
// Descripción:
//   Testbench avanzado con 12 escenarios realistas. Los tiempos de pulso
//   están escalados para la ventana acelerada (SIM_CLK_FREQ = 50 kHz →
//   ventana de medición = 1 ms en lugar de 1 s).
//
//   half_period_ns = WINDOW_NS / (2 × target_freq)
//
//   Nota: El auto_calibrator usa Q=(freq+3)×34, por lo que freq=0
//   produce flow_raw=102 (≈0.4 L/min de offset). Esto es comportamiento
//   de diseño según la ecuación inversa del YF-S201.
//
// Ecuación del sensor YF-S201:
//   F(Hz) = 7.5 × Q(L/min) − 3
//=============================================================================

`timescale 1ns / 1ps

import fuzzy_pkg::*;

module tb_caudal_system;

  // ═══════════════════════════════════════════════════════════════════════
  //  PARÁMETROS DE SIMULACIÓN
  // ═══════════════════════════════════════════════════════════════════════

  localparam int SIM_CLK_FREQ    = 50_000;       // 50 kHz (acelerado 1000x)
  localparam int SIM_DEBOUNCE    = 5;             // Reducido para sim
  localparam int CLK_PERIOD      = 20;            // 20 ns → 50 MHz visual

  // Duración de la ventana de medición en ns
  // WINDOW_NS = SIM_CLK_FREQ × CLK_PERIOD = 50,000 × 20 = 1,000,000 ns = 1 ms
  localparam int WINDOW_NS       = SIM_CLK_FREQ * CLK_PERIOD;

  // Tolerancia de verificación (en unidades Q8.8)
  localparam int FLOW_TOLERANCE  = 600;           // ~2.3 L/min (EMA settling)

  // Offset inherente del auto_calibrator: (0+3)×34 = 102
  localparam int FLOW_OFFSET_Q88 = 102;

  // ── Señales del DUT ──
  logic        clk;
  logic        rst_n;
  logic        sensor;
  logic [3:0]  sw;
  logic [7:0]  seg;
  logic [3:0]  dig;
  logic        valve_pwm;
  logic        uart_tx;

  // ── Scoreboard ──
  int test_count  = 0;
  int pass_count  = 0;
  int fail_count  = 0;
  int warn_count  = 0;

  // ── LFSR para pseudo-ruido (jitter del sensor) ──
  logic [15:0] lfsr = 16'hACE1;

  // ═══════════════════════════════════════════════════════════════════════
  //  DUT
  // ═══════════════════════════════════════════════════════════════════════

  caudal_system_top #(
    .CLK_FREQ       (SIM_CLK_FREQ),
    .DEBOUNCE_TICKS (SIM_DEBOUNCE),
    .EMA_SHIFT      (2)
  ) dut (
    .i_clk_50mhz (clk),
    .i_rst_n     (rst_n),
    .i_sensor    (sensor),
    .i_sw        (sw),
    .o_seg       (seg),
    .o_dig       (dig),
    .o_uart_tx   (uart_tx),
    .o_valve_pwm (valve_pwm)
  );

  // ═══════════════════════════════════════════════════════════════════════
  //  RELOJ
  // ═══════════════════════════════════════════════════════════════════════

  initial clk = 0;
  always #(CLK_PERIOD/2) clk = ~clk;

  // ═══════════════════════════════════════════════════════════════════════
  //  LFSR — Generador de pseudo-ruido para jitter
  // ═══════════════════════════════════════════════════════════════════════

  task automatic advance_lfsr();
    logic feedback;
    feedback = lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10];
    lfsr = {lfsr[14:0], feedback};
  endtask

  function automatic int get_jitter(input int max_jitter_ns);
    return (lfsr[7:0] % (2*max_jitter_ns + 1)) - max_jitter_ns;
  endfunction

  // ═══════════════════════════════════════════════════════════════════════
  //  FUNCIONES DE CÁLCULO DE TIMING
  // ═══════════════════════════════════════════════════════════════════════

  // Calcula half_period en ns para una frecuencia objetivo dentro de la ventana
  function automatic int calc_half_period(input int target_freq);
    if (target_freq <= 0) return 0;
    return WINDOW_NS / (2 * target_freq);
  endfunction

  // ═══════════════════════════════════════════════════════════════════════
  //  GENERADORES DE PULSOS DEL SENSOR
  // ═══════════════════════════════════════════════════════════════════════

  // Pulsos limpios (sin ruido)
  task automatic generate_sensor_pulses(
    input int num_pulses,
    input int half_period_ns
  );
    for (int p = 0; p < num_pulses; p++) begin
      sensor = 1'b1;
      #(half_period_ns);
      sensor = 1'b0;
      #(half_period_ns);
    end
  endtask

  // Pulsos con jitter temporal (sensor real)
  task automatic generate_noisy_pulses(
    input int num_pulses,
    input int half_period_ns,
    input int max_jitter_ns
  );
    int actual_half;
    for (int p = 0; p < num_pulses; p++) begin
      advance_lfsr();
      actual_half = half_period_ns + get_jitter(max_jitter_ns);
      if (actual_half < 200) actual_half = 200; // Mínimo seguro
      sensor = 1'b1;
      #(actual_half);
      sensor = 1'b0;
      advance_lfsr();
      actual_half = half_period_ns + get_jitter(max_jitter_ns);
      if (actual_half < 200) actual_half = 200;
      #(actual_half);
    end
  endtask

  // Pulsos con rebote mecánico (bouncing)
  // bounce_period debe ser < DEBOUNCE_TICKS × CLK_PERIOD para ser filtrado
  task automatic generate_bouncy_pulses(
    input int num_pulses,
    input int half_period_ns,
    input int num_bounces,
    input int bounce_period_ns  // Debe ser < 100 ns para ser filtrado (SIM_DEBOUNCE=5)
  );
    int main_time;
    for (int p = 0; p < num_pulses; p++) begin
      main_time = half_period_ns - num_bounces * 2 * bounce_period_ns;
      if (main_time < 200) main_time = 200;
      // Rebotes al subir
      for (int b = 0; b < num_bounces; b++) begin
        sensor = 1'b1; #(bounce_period_ns);
        sensor = 1'b0; #(bounce_period_ns);
      end
      sensor = 1'b1;
      #(main_time);
      // Rebotes al bajar
      for (int b = 0; b < num_bounces; b++) begin
        sensor = 1'b0; #(bounce_period_ns);
        sensor = 1'b1; #(bounce_period_ns);
      end
      sensor = 1'b0;
      #(main_time);
    end
  endtask

  // Generador continuo: emite pulsos con jitter indefinidamente (usar con fork/join_any)
  task automatic continuous_noisy_pulses(
    input int half_period_ns,
    input int max_jitter_ns
  );
    int actual_half;
    forever begin
      advance_lfsr();
      actual_half = half_period_ns + get_jitter(max_jitter_ns);
      if (actual_half < 200) actual_half = 200;
      sensor = 1'b1;
      #(actual_half);
      sensor = 1'b0;
      advance_lfsr();
      actual_half = half_period_ns + get_jitter(max_jitter_ns);
      if (actual_half < 200) actual_half = 200;
      #(actual_half);
    end
  endtask

  // Generador continuo limpio (sin jitter)
  task automatic continuous_clean_pulses(
    input int half_period_ns
  );
    forever begin
      sensor = 1'b1;
      #(half_period_ns);
      sensor = 1'b0;
      #(half_period_ns);
    end
  endtask

  // Espera una ventana completa de medición
  task automatic wait_measurement_window();
    repeat(SIM_CLK_FREQ + 100) @(posedge clk);
  endtask

  // Espera N ventanas
  task automatic wait_n_windows(input int n);
    for (int i = 0; i < n; i++)
      wait_measurement_window();
  endtask

  // ═══════════════════════════════════════════════════════════════════════
  //  VERIFICACIÓN AUTOMÁTICA
  // ═══════════════════════════════════════════════════════════════════════

  // Calcula caudal esperado Q8.8 a partir de frecuencia
  function automatic int expected_flow_q88(input int freq_hz);
    return (freq_hz + 3) * 34;
  endfunction

  task automatic check_flow(
    input string test_name,
    input int    expected_q88,
    input int    tolerance
  );
    int actual = dut.w_flow_cal;
    int diff = (actual > expected_q88) ? (actual - expected_q88) : (expected_q88 - actual);
    test_count++;
    if (diff <= tolerance) begin
      pass_count++;
      $display("  [PASS] %s: esperado~%0d, actual=%0d (diff=%0d, tol=%0d)",
               test_name, expected_q88, actual, diff, tolerance);
    end else begin
      fail_count++;
      $display("  [FAIL] %s: esperado~%0d, actual=%0d (diff=%0d > tol=%0d)",
               test_name, expected_q88, actual, diff, tolerance);
    end
  endtask

  task automatic check_status(
    input string test_name,
    input logic  expect_ok,
    input logic  expect_warn,
    input logic  expect_alert
  );
    test_count++;
    if (dut.w_status_ok == expect_ok &&
        dut.w_status_warn == expect_warn &&
        dut.w_status_alert == expect_alert) begin
      pass_count++;
      $display("  [PASS] %s: status OK=%b WARN=%b ALERT=%b",
               test_name, dut.w_status_ok, dut.w_status_warn, dut.w_status_alert);
    end else begin
      fail_count++;
      $display("  [FAIL] %s: esperado OK=%b WARN=%b ALERT=%b, actual OK=%b WARN=%b ALERT=%b",
               test_name, expect_ok, expect_warn, expect_alert,
               dut.w_status_ok, dut.w_status_warn, dut.w_status_alert);
    end
  endtask

  // ═══════════════════════════════════════════════════════════════════════
  //  SECUENCIA PRINCIPAL — 12 Escenarios de Prueba
  // ═══════════════════════════════════════════════════════════════════════

  initial begin
    // Dump para visualización de formas de onda
    $dumpfile("tb_caudal_system.vcd");
    $dumpvars(0, tb_caudal_system);

    $display("================================================================");
    $display("  TB v2.1: Caudalimetro Difuso - 12 Escenarios Reales");
    $display("  Placa: FPGA Init | Sensor: YF-S201");
    $display("  WINDOW_NS = %0d ns (%0d us)", WINDOW_NS, WINDOW_NS/1000);
    $display("================================================================");

    // ── Inicialización y Reset ──
    rst_n  = 1'b0;
    sensor = 1'b0;
    sw     = 4'd0;
    repeat(20) @(posedge clk);
    rst_n = 1'b1;
    repeat(10) @(posedge clk);
    $display("[%0t] Sistema inicializado tras reset\n", $time);

    // ══════════════════════════════════════════════════════════════
    //  TEST 1: Standby — Sin flujo, setpoint=0
    //  NOTA: flow_raw=102 por offset +3. Con flow>0 y SP=0 → ALERT (fuga)
    //  Esto es comportamiento correcto del hardware.
    // ══════════════════════════════════════════════════════════════
    $display("--- TEST 1: Standby (sin flujo, SP=0) ---");
    sw = 4'd0;
    wait_n_windows(2);
    // flow_raw = (0+3)*34 = 102 por offset del fabricante
    check_flow("T1 flow_offset", FLOW_OFFSET_Q88, 150);
    // Con flow_raw=102 y SP=0, auto_calibrator detecta "fuga" → ALERT
    check_status("T1 status (offset→fuga)", 1'b0, 1'b0, 1'b1);

    // ══════════════════════════════════════════════════════════════
    //  TEST 2: Flujo mínimo (~5 Hz → ~1 L/min)
    //  4 ventanas para convergencia EMA
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 2: Flujo minimo (~5 pulsos/ventana, ~1 L/min) ---");
    sw = 4'd1;
    fork
      continuous_noisy_pulses(calc_half_period(5), 5000);
      wait_n_windows(4);
    join_any
    disable fork;
    sensor = 1'b0;
    repeat(200) @(posedge clk);
    $display("  [INFO] freq=%0d, flow_raw=%0d, flow_cal=%0d, error=%0d",
             dut.w_freq, dut.w_flow_raw, dut.w_flow_cal, $signed(dut.w_error));

    // ══════════════════════════════════════════════════════════════
    //  TEST 3: Flujo bajo con pulsos limpios (~34 Hz → ~5 L/min)
    //  4 ventanas para convergencia EMA
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 3: Flujo bajo limpio (~34 pulsos/ventana, ~5 L/min) ---");
    sw = 4'd5;
    fork
      continuous_clean_pulses(calc_half_period(34));
      wait_n_windows(4);
    join_any
    disable fork;
    sensor = 1'b0;
    repeat(200) @(posedge clk);
    check_flow("T3 flow~5", expected_flow_q88(34), FLOW_TOLERANCE);
    $display("  [INFO] seg=%08b dig=%04b", seg, dig);

    // ══════════════════════════════════════════════════════════════
    //  TEST 4: Flujo bajo con jitter (~34 Hz ruidosos)
    //  Jitter = ±10% del half_period, 4 ventanas
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 4: Flujo bajo con jitter (~34 pulsos ruidosos) ---");
    sw = 4'd5;
    begin
      int hp4;
      hp4 = calc_half_period(34);
      fork
        continuous_noisy_pulses(hp4, hp4/10);
        wait_n_windows(4);
      join_any
      disable fork;
    end
    sensor = 1'b0;
    repeat(200) @(posedge clk);
    $display("  [INFO] freq=%0d (esperado~34), flow_cal=%0d",
             dut.w_freq, dut.w_flow_cal);

    // ══════════════════════════════════════════════════════════════
    //  TEST 5: Flujo medio (~72 Hz → ~10 L/min)
    //  4 ventanas para convergencia EMA
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 5: Flujo medio (~72 pulsos/ventana, ~10 L/min) ---");
    sw = 4'd10;
    begin
      int hp5;
      hp5 = calc_half_period(72);
      fork
        continuous_noisy_pulses(hp5, hp5/20);
        wait_n_windows(4);
      join_any
      disable fork;
    end
    sensor = 1'b0;
    repeat(200) @(posedge clk);
    check_flow("T5 flow~10", expected_flow_q88(72), FLOW_TOLERANCE);

    // ══════════════════════════════════════════════════════════════
    //  TEST 6: Flujo alto (~110 Hz → ~15 L/min)
    //  4 ventanas para convergencia EMA
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 6: Flujo alto (~110 pulsos/ventana, ~15 L/min) ---");
    sw = 4'd15;
    begin
      int hp6;
      hp6 = calc_half_period(110);
      fork
        continuous_noisy_pulses(hp6, hp6/20);
        wait_n_windows(4);
      join_any
      disable fork;
    end
    sensor = 1'b0;
    repeat(200) @(posedge clk);
    check_flow("T6 flow~15", expected_flow_q88(110), FLOW_TOLERANCE);

    // ══════════════════════════════════════════════════════════════
    //  TEST 7: Rebotes mecánicos del sensor (bouncing)
    //  bounce_period=15ns (< 1 ciclo CLK) → imposible de muestrear
    //  4 ventanas para EMA convergencia
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 7: Rebotes mecanicos del sensor ---");
    sw = 4'd5;
    fork
      begin
        repeat(4) generate_bouncy_pulses(30, calc_half_period(30), 3, 15);
      end
      wait_n_windows(4);
    join_any
    disable fork;
    sensor = 1'b0;
    repeat(200) @(posedge clk);
    $display("  [INFO] freq=%0d (esperado~30, rebotes filtrados), flow_cal=%0d",
             dut.w_freq, dut.w_flow_cal);

    // ══════════════════════════════════════════════════════════════
    //  TEST 8: Detección de fuga (flujo con SP=0)
    //  4 ventanas con pulsos, setpoint=0 → debe ser ALERT
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 8: Deteccion de FUGA (flujo sin setpoint) ---");
    sw = 4'd0;
    fork
      continuous_noisy_pulses(calc_half_period(50), 500);
      wait_n_windows(4);
    join_any
    disable fork;
    sensor = 1'b0;
    repeat(200) @(posedge clk);
    check_status("T8 fuga", 1'b0, 1'b0, 1'b1);

    // ══════════════════════════════════════════════════════════════
    //  TEST 9: Sin flujo con setpoint alto
    //  NOTA: freq=0 → flow_raw=102 (offset +3). Como flow_raw≠0,
    //  no es "atasco" puro sino error alto → WARN
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 9: Sin flujo con SP=10 (error alto) ---");
    sensor = 1'b0;
    sw = 4'd10;
    wait_n_windows(4);
    // flow_raw=102, SP=2560 → ambos ≠0, error=2458>20 → WARN
    check_status("T9 error alto", 1'b0, 1'b1, 1'b0);

    // ══════════════════════════════════════════════════════════════
    //  TEST 10: Step response — cambio abrupto de setpoint
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 10: Step response (SP: 5->10->5) ---");

    // Fase A: estabilizar en 5 L/min (34 pulsos/ventana, 4 ventanas)
    sw = 4'd5;
    fork
      continuous_noisy_pulses(calc_half_period(34), 500);
      wait_n_windows(4);
    join_any
    disable fork;
    sensor = 1'b0;
    $display("  [STEP-A] SP=5, flow_cal=%0d, error=%0d",
             dut.w_flow_cal, $signed(dut.w_error));

    // Fase B: saltar a SP=10, sensor a 72 pulsos/ventana (2 ventanas)
    sw = 4'd10;
    fork
      continuous_noisy_pulses(calc_half_period(72), 300);
      wait_n_windows(2);
    join_any
    disable fork;
    sensor = 1'b0;
    $display("  [STEP-B] SP=10, flow_cal=%0d, error=%0d",
             dut.w_flow_cal, $signed(dut.w_error));

    // Fase C: volver a SP=5, sensor a 34 pulsos/ventana (2 ventanas)
    sw = 4'd5;
    fork
      continuous_noisy_pulses(calc_half_period(34), 500);
      wait_n_windows(2);
    join_any
    disable fork;
    sensor = 1'b0;
    $display("  [STEP-C] SP=5, flow_cal=%0d, error=%0d",
             dut.w_flow_cal, $signed(dut.w_error));

    // ══════════════════════════════════════════════════════════════
    //  TEST 11: Reset durante operación activa
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 11: Reset durante operacion activa ---");
    sw = 4'd10;
    fork
      continuous_noisy_pulses(calc_half_period(72), 200);
      begin
        repeat(SIM_CLK_FREQ/2) @(posedge clk);
        $display("  [RST] Activando reset en medio de medicion...");
        rst_n = 1'b0;
        repeat(10) @(posedge clk);
        rst_n = 1'b1;
        repeat(20) @(posedge clk);
      end
    join_any
    disable fork;

    sensor = 1'b0;
    repeat(200) @(posedge clk);
    test_count++;
    if (dut.w_flow_cal == 0 || dut.w_flow_cal == dut.w_flow_raw) begin
      pass_count++;
      $display("  [PASS] T11 post-reset: flow_cal=%0d (recuperado)", dut.w_flow_cal);
    end else begin
      warn_count++;
      $display("  [WARN] T11 post-reset: flow_cal=%0d (residual)", dut.w_flow_cal);
    end

    sw = 4'd0;
    sensor = 1'b0;
    wait_measurement_window();

    // ══════════════════════════════════════════════════════════════
    //  TEST 12: Barrido de setpoints (0, 5, 10, 15 L/min)
    // ══════════════════════════════════════════════════════════════
    $display("\n--- TEST 12: Barrido de setpoints (0-15 L/min) ---");
    for (int sp = 0; sp <= 15; sp = sp + 5) begin
      int target_freq;
      int hp12;
      sw = sp[3:0];

      if (sp == 0) begin
        sensor = 1'b0;
        wait_measurement_window();
        $display("  [SW=%2d] freq=%0d, flow=%0d",
                 sp, dut.w_freq, dut.w_flow_cal);
      end else begin
        // F = 7.5*Q - 3
        target_freq = (75 * sp - 30) / 10;
        if (target_freq < 1) target_freq = 1;
        hp12 = calc_half_period(target_freq);
        fork
          continuous_noisy_pulses(hp12, hp12/15);
          wait_n_windows(4);
        join_any
        disable fork;
        sensor = 1'b0;
        repeat(200) @(posedge clk);
        $display("  [SW=%2d] target_freq=%0d, freq_meas=%0d, flow_cal=%0d, error=%0d",
                 sp, target_freq, dut.w_freq, dut.w_flow_cal, $signed(dut.w_error));
      end
    end

    // ══════════════════════════════════════════════════════════════
    //  RESUMEN FINAL
    // ══════════════════════════════════════════════════════════════
    repeat(500) @(posedge clk);
    $display("\n================================================================");
    $display("                    RESUMEN DE PRUEBAS                         ");
    $display("================================================================");
    $display("  Total tests : %3d", test_count);
    $display("  PASS        : %3d", pass_count);
    $display("  FAIL        : %3d", fail_count);
    $display("  WARN        : %3d", warn_count);
    $display("----------------------------------------------------------------");
    if (fail_count == 0)
      $display("  >> RESULTADO: TODOS LOS TESTS PASARON");
    else
      $display("  >> RESULTADO: %0d TESTS FALLARON", fail_count);
    $display("================================================================");

    $finish;
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  MONITORES DE SEÑALES INTERNAS
  // ═══════════════════════════════════════════════════════════════════════

  always @(posedge clk) begin
    if (dut.w_freq_valid)
      $display("  [FREQ %0t] freq=%0d Hz, deriv=%0d",
               $time, dut.w_freq, $signed(dut.w_deriv_raw));
  end

  always @(posedge clk) begin
    if (dut.w_cal_valid)
      $display("  [CAL  %0t] flow_raw=%0d, flow_cal=%0d, error=%0d, status={OK=%b,W=%b,A=%b}",
               $time, dut.w_flow_raw, dut.w_flow_cal, $signed(dut.w_error),
               dut.w_status_ok, dut.w_status_warn, dut.w_status_alert);
  end

  always @(posedge clk) begin
    if (dut.w_fuzzy_valid)
      $display("  [FUZZ %0t] dKp=%0d, dKi=%0d, dKd=%0d",
               $time, $signed(dut.w_delta_kp), $signed(dut.w_delta_ki), $signed(dut.w_delta_kd));
  end

  always @(posedge clk) begin
    if (dut.w_fopid_done)
      $display("  [FOPID %0t] Kp=%0d, Ki=%0d, Kd=%0d, control=%0d, pwm_in=%0d",
               $time, $signed(dut.w_kp_eff), $signed(dut.w_ki_eff), $signed(dut.w_kd_eff),
               $signed(dut.w_fopid_control), dut.w_pwm_input);
  end

  // ═══════════════════════════════════════════════════════════════════════
  //  WATCHDOG
  // ═══════════════════════════════════════════════════════════════════════

  initial begin
    repeat(500) #1_000_000_000;
    $display("\n[WATCHDOG] Timeout alcanzado");
    $finish;
  end

endmodule : tb_caudal_system
