# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles

# The design runs a self-checking sweep over the 512x16 SRAM block:
# write, read and compare every location. One location takes three cycles
# (WRITE, READ, CHECK).
SWEEP_CYCLES = 512 * 3
MARGIN = 64


async def reset(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 2)


def bit(vec, index):
    return (int(vec) >> index) & 1


@cocotb.test()
async def test_sram_sweep(dut):
    dut._log.info("Start")

    # 50 MHz
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    await reset(dut)

    dut._log.info("Wait for the full sweep")
    await ClockCycles(dut.clk, SWEEP_CYCLES + MARGIN)

    assert bit(dut.uo_out.value, 1) == 1, "done did not go high"
    assert bit(dut.uo_out.value, 2) == 0, "SRAM mismatch reported"
    assert bit(dut.uo_out.value, 3) == 1, "pass not set"
    assert bit(dut.uo_out.value, 0) == 0, "still busy after done"

    # The last read is address 511. The block holds {7'h55, 9'h1ff} = 0xabff,
    # so the low byte on uio_out is 0xff.
    assert int(dut.uio_oe.value) == 0xFF
    assert int(dut.uio_out.value) == 0xFF, "sram_prog readback low byte"

    dut._log.info("Restart and run again")
    dut.ui_in.value = 0x02  # restart
    await ClockCycles(dut.clk, 2)
    assert bit(dut.uo_out.value, 0) == 1, "busy not set after restart"
    dut.ui_in.value = 0x00
    await ClockCycles(dut.clk, SWEEP_CYCLES + MARGIN)
    assert bit(dut.uo_out.value, 1) == 1, "done not set after restart"
    assert bit(dut.uo_out.value, 2) == 0, "mismatch after restart"
    assert bit(dut.uo_out.value, 3) == 1, "pass not set after restart"

    dut._log.info("All cases passed")
