import os
from pathlib import Path
from cocotb_tools.runner import get_runner

def test_pt100():
    sim = os.getenv("SIM", "questa")
    runner = get_runner(sim)
    runner.build(
        verilog_sources=[Path("../rtl/pt100_linearizer.sv")],
        hdl_toplevel="pt100_linearizer",
        always=True,
    )
    runner.test(
        hdl_toplevel="pt100_linearizer",
        test_module="test_pt100",
    )

def test_i2c_adc():
    sim = os.getenv("SIM", "questa")
    runner = get_runner(sim)
    runner.build(
        verilog_sources=[
            Path("../rtl/i2c_master.sv"),
            Path("../rtl/ads1115_ctrl.sv"),
            Path("../rtl/pt100_linearizer.sv"),
            Path("../rtl/kalman_temp.sv"),
            Path("../rtl/seven_seg_driver.sv"),
            Path("../temperature_standalone/temp_only_top.sv")
        ],
        hdl_toplevel="temp_only_top",
        parameters={"TEMP_SAMPLE_HZ": 500000}, # Fast tick!
        always=True,
    )
    runner.test(
        hdl_toplevel="temp_only_top",
        test_module="test_i2c_adc",
    )

if __name__ == "__main__":
    test_pt100()
    test_i2c_adc()
