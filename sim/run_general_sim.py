import os
from cocotb_tools.runner import get_runner

def test_caudal_runner():
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "questa")
    
    proj_path = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    
    sources = [
        os.path.join(proj_path, "rtl", "fuzzy_pkg.sv"),
        os.path.join(proj_path, "rtl", "fopid_pkg.sv"),
        os.path.join(proj_path, "rtl", "fopid_coeffs_pkg.sv"),
        os.path.join(proj_path, "rtl", "biquad_cascade.sv"),
        os.path.join(proj_path, "rtl", "fuzzifier.sv"),
        os.path.join(proj_path, "rtl", "defuzzifier.sv"),
        os.path.join(proj_path, "rtl", "fuzzy_supervisor.sv"),
        os.path.join(proj_path, "rtl", "fopid_core.sv"),
        os.path.join(proj_path, "rtl", "ema_filter.sv"),
        os.path.join(proj_path, "rtl", "freq_counter.sv"),
        os.path.join(proj_path, "rtl", "pulse_detector.sv"),
        os.path.join(proj_path, "rtl", "pwm_generator.sv"),
        os.path.join(proj_path, "rtl", "auto_calibrator.sv"),
        os.path.join(proj_path, "rtl", "i2c_master.sv"),
        os.path.join(proj_path, "rtl", "ads1115_ctrl.sv"),
        os.path.join(proj_path, "rtl", "pt100_linearizer.sv"),
        os.path.join(proj_path, "rtl", "kalman_temp.sv"),
        os.path.join(proj_path, "rtl", "seven_seg_driver.sv"),
        os.path.join(proj_path, "rtl", "led_status.sv"),
        os.path.join(proj_path, "rtl", "uart_tx.sv"),
        os.path.join(proj_path, "rtl", "clk_divider.sv"),
        os.path.join(proj_path, "rtl", "caudal_system_top.sv"),
        os.path.join(proj_path, "sim", "tb_caudal_system_cocotb.sv")
    ]
    
    runner = get_runner(sim)
    runner.build(
        sources=sources,
        hdl_toplevel="tb_caudal_system_cocotb",
        always=True,
    )

    runner.test(
        hdl_toplevel="tb_caudal_system_cocotb",
        test_module="test_system_integration"
    )

if __name__ == "__main__":
    print("="*64)
    print(" Iniciando compilacion de fuentes SystemVerilog...")
    print(" Simulador seleccionado: questa")
    print("="*64)
    test_caudal_runner()
    print("="*64)
    print(" SIMULACION FINALIZADA EXITOSAMENTE")
    print("="*64)
