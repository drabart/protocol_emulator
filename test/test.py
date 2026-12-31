# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0
#
# Bring-up test for the PE16 CPU top.  The host loads instruction words through
# the byte-wide parallel loader, releases the CPU, and checks halt/illegal
# status plus the register debug port.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, Timer

# Instruction encoders (see docs/instruction_set.md).
OP_MOVI = 0x3
OP_CTRL = 0xF
SYS_HALT = 2


def movi(rd, imm8):
    return (OP_MOVI << 12) | (rd << 8) | (imm8 & 0xFF)


def ctrl(subop):
    return (OP_CTRL << 12) | (subop << 8)


def bit(value, index):
    return (int(value) >> index) & 1


async def reset_into_load_mode(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 1 << 4  # load_mode = 1, CPU held in reset
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 2)


async def load_word(dut, addr, data):
    # Address low byte.
    dut.ui_in.value = addr & 0xFF
    dut.uio_in.value = (1 << 4) | (1 << 0)
    await RisingEdge(dut.clk)

    # Address high bits.
    dut.ui_in.value = (addr >> 8) & 0x3
    dut.uio_in.value = (1 << 4) | (1 << 1)
    await RisingEdge(dut.clk)

    # Instruction low byte.
    dut.ui_in.value = data & 0xFF
    dut.uio_in.value = (1 << 4) | (1 << 2)
    await RisingEdge(dut.clk)

    # Instruction high byte + write.
    dut.ui_in.value = (data >> 8) & 0xFF
    dut.uio_in.value = (1 << 4) | (1 << 3)
    await RisingEdge(dut.clk)

    dut.uio_in.value = 1 << 4
    await Timer(1, unit="ns")


async def run_cpu(dut):
    # Release load_mode; the CPU starts from address 0.
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    await RisingEdge(dut.clk)

    for _ in range(200):
        await RisingEdge(dut.clk)
        if bit(dut.uo_out.value, 0):
            await ClockCycles(dut.clk, 2)
            return
    raise AssertionError("CPU did not halt")


async def read_reg_byte(dut, reg, high):
    dut.ui_in.value = (reg & 0xF) | (0x10 if high else 0)
    await Timer(1, unit="ns")
    return int(dut.uio_out.value)


@cocotb.test()
async def test_movi_and_halt(dut):
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    await reset_into_load_mode(dut)
    await load_word(dut, 0, movi(1, 0xAB))
    await load_word(dut, 1, ctrl(SYS_HALT))
    await run_cpu(dut)

    status = int(dut.uo_out.value)
    assert bit(status, 0) == 1, "halted not set"
    assert bit(status, 1) == 0, "illegal unexpectedly set"
    assert (status >> 2) & 0x3 == 3, "state is not ST_CPU_HALT"
    assert (status >> 4) & 0xF == 1, "PC is not the HALT address"

    assert int(dut.uio_oe.value) == 0xFF, "debug port is not driving"
    assert await read_reg_byte(dut, 1, 0) == 0xAB, "R1 low byte"
    assert await read_reg_byte(dut, 1, 1) == 0x00, "R1 high byte"


@cocotb.test()
async def test_illegal_instruction(dut):
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    await reset_into_load_mode(dut)
    await load_word(dut, 0, 0x7000)  # free opcode
    await run_cpu(dut)

    status = int(dut.uo_out.value)
    assert bit(status, 0) == 1, "halted not set"
    assert bit(status, 1) == 1, "illegal not set"
    assert (status >> 2) & 0x3 == 3, "state is not ST_CPU_HALT"
    assert (status >> 4) & 0xF == 0, "PC should stay at the illegal word"
