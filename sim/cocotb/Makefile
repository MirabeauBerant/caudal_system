SIM ?= icarus
TOPLEVEL_LANG ?= verilog

# Paths
RTL_DIR = $(PWD)/../../rtl

# Sources (El paquete difuso DEBE ir primero)
VERILOG_SOURCES += $(RTL_DIR)/fuzzy_pkg.sv
VERILOG_SOURCES += $(RTL_DIR)/clk_divider.sv
VERILOG_SOURCES += $(RTL_DIR)/pulse_detector.sv
VERILOG_SOURCES += $(RTL_DIR)/freq_counter.sv
VERILOG_SOURCES += $(RTL_DIR)/ema_filter.sv
VERILOG_SOURCES += $(RTL_DIR)/fuzzifier.sv
VERILOG_SOURCES += $(RTL_DIR)/rule_base.sv
VERILOG_SOURCES += $(RTL_DIR)/defuzzifier.sv
VERILOG_SOURCES += $(RTL_DIR)/fuzzy_controller.sv
VERILOG_SOURCES += $(RTL_DIR)/auto_calibrator.sv
VERILOG_SOURCES += $(RTL_DIR)/seven_seg_driver.sv
VERILOG_SOURCES += $(RTL_DIR)/led_status.sv
VERILOG_SOURCES += $(RTL_DIR)/caudal_system_top.sv

# HIL Testbench params
MODULE ?= test_hil_bridge
TOPLEVEL ?= caudal_system_top

include $(shell cocotb-config --makefiles)/Makefile.sim
