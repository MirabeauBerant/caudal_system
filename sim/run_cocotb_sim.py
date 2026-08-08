#=============================================================================
# run_cocotb_sim.py — Script ejecutor para simulación Cocotb
#=============================================================================
import os
import sys
from pathlib import Path
from cocotb_tools.runner import get_runner

def main():
    sim = os.getenv("SIM", "questa")
    
    # Directorios base (forzar os.chdir a sim_dir para alinear library mappings de Questa)
    sim_dir = Path(__file__).resolve().parent
    os.chdir(sim_dir)
    
    proj_dir = Path("..")
    rtl_dir = proj_dir / "rtl"
    
    # Lista de archivos de diseño en orden de dependencias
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
        proj_dir / "calibrator_pt100" / "pt100_calibrator.sv",
        rtl_dir / "caudal_system_top.sv",
        Path("tb_caudal_system_cocotb.sv")
    ]
    
    # Convertir paths a strings
    sources_str = [str(p) for p in sources]
    
    print("================================================================")
    print(" Iniciando compilacion de fuentes SystemVerilog...")
    print(f" Simulador seleccionado: {sim}")
    print("================================================================")
    
    runner = get_runner(sim)
    
    # Compilación
    build_args = []
    if sim == "questa":
        build_args = ["-timescale", "1ns/1ps"]
        
    runner.build(
        sources=sources_str,
        hdl_toplevel="tb_caudal_system_cocotb",
        build_dir=".",
        build_args=build_args
    )
    
    print("\n================================================================")
    print(" Ejecutando testbench Cocotb...")
    print("================================================================")
    
    # Ejecutar test
    try:
        runner.test(
            hdl_toplevel="tb_caudal_system_cocotb",
            test_module="test_caudal_system",
            test_dir=".",
        )
        print("\n================================================================")
        print(" SIMULACION FINALIZADA EXITOSAMENTE")
        print("================================================================")
    except Exception as e:
        print("\n================================================================")
        print(f" ERROR DURANTE LA SIMULACION: {e}")
        print("================================================================")
        sys.exit(1)

if __name__ == "__main__":
    main()
