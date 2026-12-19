# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles

# The design writes ui_in into a 16-entry register file every cycle and
# reads it back with a 3-cycle pointer offset (write counter starts at 3,
# read counter at 0). With a constant input, all entries are rewritten
# within 16 cycles, after which uo_out follows ui_in.


@cocotb.test()
async def test_project(dut):
    dut._log.info("Start")

    # 50 MHz
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    dut._log.info("Reset")
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1

    dut._log.info("Test register-file smoke path")
    for value in (0x5A, 0xA5, 0x00, 0xFF):
        dut.ui_in.value = value
        # 16 cycles to rewrite every entry, plus margin for the offset.
        await ClockCycles(dut.clk, 20)
        assert dut.uo_out.value == value, (
            f"uo_out {int(dut.uo_out.value):#04x} != {value:#04x}"
        )
        assert dut.uio_out.value == 0
        assert dut.uio_oe.value == 0

    dut._log.info("All cases passed")
