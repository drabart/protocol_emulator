# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles


@cocotb.test()
async def test_project(dut):
    dut._log.info("Start")

    # Set the clock period to 10 us (100 KHz)
    clock = Clock(dut.clk, 10, unit="us")
    cocotb.start_soon(clock.start())

    # Reset
    dut._log.info("Reset")
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1

    dut._log.info("Test project behavior")

    cases = [
        (0, 0),
        (20, 30),
        (255, 1),
        (255, 255),
        (0xAA, 0x55),
        (0x0F, 0x01),
    ]

    for a, b in cases:
        dut.ui_in.value = a
        dut.uio_in.value = b

        await ClockCycles(dut.clk, 1)

        expected = (a + b) & 0xFF
        assert dut.uo_out.value == expected
        assert dut.uio_out.value == 0
        assert dut.uio_oe.value == 0

    dut._log.info("All cases passed")
