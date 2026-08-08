#=============================================================================
# run_pt100_cusco_sim.py — Ejecutor Cocotb para testbench PT100 Cusco
#
# Compila pt100_linearizer.sv + kalman_temp.sv con wrapper cocotb y
# ejecuta los 5 tests del perfil térmico Cusco (−20 a +80 °C).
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
        rtl_dir / "pt100_linearizer.sv",
        rtl_dir / "kalman_temp.sv",
        Path("tb_pt100_cusco_cocotb.sv"),
    ]

    sources_str = [str(p) for p in sources]

    print("================================================================")
    print(" PT100 CUSCO — Compilando subsistema térmico...")
    print(f" Simulador: {sim}")
    print("================================================================")

    runner = get_runner(sim)

    build_args = []
    if sim == "questa":
        build_args = ["-timescale", "1ns/1ps"]

    runner.build(
        sources=sources_str,
        hdl_toplevel="tb_pt100_cusco_cocotb",
        build_dir=".",
        build_args=build_args,
    )

    print("\n================================================================")
    print(" Ejecutando tests PT100 Cusco (5 escenarios)...")
    print("================================================================")

    try:
        runner.test(
            hdl_toplevel="tb_pt100_cusco_cocotb",
            test_module="test_pt100_cusco",
            test_dir=".",
        )
        print("\n================================================================")
        print(" PT100 CUSCO — TODOS LOS TESTS PASARON")
        print("================================================================")
    except Exception as e:
        print(f"\n ERROR: {e}")
        sys.exit(1)

if __name__ == "__main__":
    main()
