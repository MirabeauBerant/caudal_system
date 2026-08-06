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
        rtl_dir / "fuzzy_pkg.sv",
        rtl_dir / "ema_filter.sv",
        rtl_dir / "kalman_temp.sv",
        rtl_dir / "fuzzifier.sv",
        rtl_dir / "rule_base.sv",
        rtl_dir / "defuzzifier.sv",
        rtl_dir / "fuzzy_supervisor.sv",
        Path("tb_intelligent_units.sv")
    ]
    
    sources_str = [str(p) for p in sources]
    print("Iniciando compilacion de unidades inteligentes...")
    
    runner = get_runner(sim)
    
    build_args = []
    if sim == "questa":
        build_args = ["-timescale", "1ns/1ps"]
        
    runner.build(
        sources=sources_str,
        hdl_toplevel="tb_intelligent_units",
        build_dir=".",
        build_args=build_args
    )
    
    print("Ejecutando pruebas unitarias...")
    runner.test(
        hdl_toplevel="tb_intelligent_units",
        test_module="test_intelligent_units",
        test_dir=".",
        waves=True,
    )
    print("SIMULACION DE UNIDADES FINALIZADA EXITOSAMENTE")

if __name__ == "__main__":
    main()
