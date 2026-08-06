vlib work
vlog -sv ../rtl/fopid_pkg.sv
vlog -sv ../rtl/fopid_coeffs_pkg.sv
vlog -sv ../rtl/fuzzy_pkg.sv
vlog -sv ../rtl/biquad_cascade.sv
vlog -sv ../rtl/fopid_core.sv
vlog -sv ../rtl/fuzzifier.sv
vlog -sv ../rtl/rule_base.sv
vlog -sv ../rtl/defuzzifier.sv
vlog -sv ../rtl/fuzzy_supervisor.sv
vlog -sv ../rtl/fuzzy_controller.sv
vlog -sv ../rtl/clk_divider.sv
vlog -sv ../rtl/pulse_detector.sv
vlog -sv ../rtl/freq_counter.sv
vlog -sv ../rtl/ema_filter.sv
vlog -sv ../rtl/auto_calibrator.sv
vlog -sv ../rtl/seven_seg_driver.sv
vlog -sv ../rtl/led_status.sv
vlog -sv ../rtl/uart_tx.sv
vlog -sv ../rtl/pwm_generator.sv
vlog -sv ../rtl/caudal_system_top.sv
vlog -sv tb_caudal_system.sv
vsim -c -t 1ps tb_caudal_system
run -all
exit
