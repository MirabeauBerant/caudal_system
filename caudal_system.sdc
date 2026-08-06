# ===========================================================================
# caudal_system.sdc — Synopsys Design Constraints
#
# Proyecto : Caudalímetro Difuso Embebido en FPGA
# Target   : Intel MAX 10 · 50 MHz
# ===========================================================================

# ── Reloj principal: 50 MHz ──
create_clock -name clk_50mhz -period 20.000 [get_ports {i_clk_50mhz}]

# ── Constraintes de entrada (señales asíncronas del sensor) ──
# El sensor es asíncrono: usamos set_false_path para que el timing
# analyzer no reporte violaciones en la cadena de sincronización
set_false_path -from [get_ports {i_sensor}] -to *

# ── Constraintes de entrada para switches (quasi-estáticos) ──
set_false_path -from [get_ports {i_sw[*]}] -to *

# ── Constraintes de entrada para reset (asíncrono) ──
set_false_path -from [get_ports {i_rst_n}] -to *

# ── Constraintes de salida ──
# Display y PWM no tienen requerimientos de timing estrictos
set_false_path -from * -to [get_ports {o_seg[*]}]
set_false_path -from * -to [get_ports {o_dig[*]}]
set_false_path -from * -to [get_ports {o_valve_pwm}]

# ── Incertidumbre de reloj ──
derive_clock_uncertainty
