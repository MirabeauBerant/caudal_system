vlib work
vlog -sv ../rtl/pt100_linearizer.sv
vlog -sv ../rtl/kalman_temp.sv
vlog -sv tb_pt100_subsystem.sv

vsim -c tb_pt100_subsystem
run -all
quit
