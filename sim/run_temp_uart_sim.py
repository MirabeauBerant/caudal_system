#=============================================================================
# run_temp_uart_sim.py — Runner de simulación cocotb para UART TX de temperatura
#=============================================================================
import os
import sys
from pathlib import Path
from cocotb_tools.runner import get_runner

def main():
    sim = os.getenv("SIM", "questa")
    
    sim_dir = Path(__file__).resolve().parent
    os.chdir(sim_dir)
    
    proj_dir = Path("..")
    rtl_dir = proj_dir / "rtl"
    
    sources = [
        rtl_dir / "fopid_pkg.sv",
        rtl_dir / "fopid_coeffs_pkg.sv",
        rtl_dir / "fuzzy_pkg.sv",
        rtl_dir / "biquad_cascade.sv",
        rtl_dir / "fopid_core.sv",
        rtl_dir / "fuzzifier.sv",
        rtl_dir / "rule_base.sv",
        rtl_dir / "defuzzifier.sv",
        rtl_dir / "fuzzy_supervisor.sv",
        rtl_dir / "fuzzy_controller.sv",
        rtl_dir / "clk_divider.sv",
        rtl_dir / "pulse_detector.sv",
        rtl_dir / "freq_counter.sv",
        rtl_dir / "ema_filter.sv",
        rtl_dir / "auto_calibrator.sv",
        rtl_dir / "seven_seg_driver.sv",
        rtl_dir / "led_status.sv",
        rtl_dir / "uart_tx.sv",
        rtl_dir / "uart_rx.sv",
        rtl_dir / "pwm_generator.sv",
        rtl_dir / "i2c_master.sv",
        rtl_dir / "ads1115_ctrl.sv",
        rtl_dir / "pt100_linearizer.sv",
        rtl_dir / "kalman_temp.sv",
        rtl_dir / "caudal_system_top.sv",
        Path("tb_caudal_system_top_cocotb.sv")
    ]
    
    sources_str = [str(p) for p in sources]
    
    print("=" * 70)
    print("  VERIFICACION TRANSMISION UART TX TEMPERATURA: Simulacion Cocotb")
    print(f"  Simulador: {sim}")
    print("=" * 70)
    
    runner = get_runner(sim)
    
    build_args = []
    if sim == "questa":
        build_args = ["-timescale", "1ns/1ps"]
    
    runner.build(
        sources=sources_str,
        hdl_toplevel="tb_caudal_system_top_cocotb",
        build_dir=".",
        build_args=build_args,
        always=True
    )
    
    print("\n" + "=" * 70)
    print("  Ejecutando test cocotb UART TX...")
    print("=" * 70)
    
    try:
        runner.test(
            testcase="test_temp_uart_transmission",
            hdl_toplevel="tb_caudal_system_top_cocotb",
            test_module="test_temp_uart_top",
            test_dir=".",
        )
        print("\n" + "=" * 70)
        print("  [OK] PRUEBA FINALIZADA CON EXITO")
        print("=" * 70)
    except Exception as e:
        print("\n" + "=" * 70)
        print(f"  [FAIL] ERROR: {e}")
        print("=" * 70)
        sys.exit(1)

if __name__ == "__main__":
    main()
