# SPDX-License-Identifier: Apache-2.0
#
# cocotb unit tests for src/cpu/decode/register_block.sv.
#
# Covered:
#   - asynchronous reset clears every register
#   - write/read round-trip across all addresses
#   - dual read ports read two different registers in the same cycle
#   - writeback_enable gates writes
#   - random write/read against a software model

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, Timer

# Must match the parameters used to instantiate dut in tb.v.
WIDTH = 16
SIZE = 4
DEPTH = 1 << SIZE
MASK = (1 << WIDTH) - 1

CLK_PERIOD_NS = 20  # 50 MHz


async def start_clock(dut):
    cocotb.start_soon(Clock(dut.clk, CLK_PERIOD_NS, unit="ns").start())


async def reset_dut(dut):
    dut.rst_n.value = 0
    dut.writeback_enable.value = 0
    dut.writeback_select.value = 0
    dut.writeback_value.value = 0
    dut.register_select_a.value = 0
    dut.register_select_b.value = 0
    dut.debug_select.value = 0

    await ClockCycles(dut.clk, 2)

    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


async def write_reg(dut, addr, value):
    dut.writeback_enable.value = 1
    dut.writeback_select.value = addr
    dut.writeback_value.value = value & MASK

    await RisingEdge(dut.clk)
    dut.writeback_enable.value = 0
    # Let the nonblocking assignment settle before the next read.
    await Timer(1, unit="ns")


async def read_regs(dut, addr_a, addr_b):
    dut.register_select_a.value = addr_a
    dut.register_select_b.value = addr_b
    await Timer(1, unit="ns")
    return int(dut.register_a.value), int(dut.register_b.value)


@cocotb.test()
async def test_async_reset(dut):
    """Reset is asynchronous and clears every register."""
    await start_clock(dut)

    dut.debug_select.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 3)

    # Reset should hold without any clock edge.
    for addr in range(DEPTH):
        a, b = await read_regs(dut, addr, (addr + 1) % DEPTH)
        assert a == 0, f"reg[{addr}] not cleared during reset: {a:#06x}"
        assert b == 0

    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")

    # Write one value, then assert reset again without a clock edge.
    await write_reg(dut, 5, 0xBEEF)
    a, _ = await read_regs(dut, 5, 5)
    assert a == 0xBEEF

    dut.rst_n.value = 0
    await Timer(1, unit="ns")
    a, _ = await read_regs(dut, 5, 5)
    assert a == 0, "asynchronous reset did not clear reg[5]"

    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")


@cocotb.test()
async def test_write_read_all(dut):
    """Every address can be written and read back on both ports."""
    await start_clock(dut)
    await reset_dut(dut)

    values = [((0x1000 * (i + 1)) + i) & MASK for i in range(DEPTH)]

    for addr, value in enumerate(values):
        await write_reg(dut, addr, value)

    for addr, value in enumerate(values):
        a, b = await read_regs(dut, addr, addr)
        assert a == value, f"reg[{addr}] read A {a:#06x} != {value:#06x}"
        assert b == value, f"reg[{addr}] read B {b:#06x} != {value:#06x}"


@cocotb.test()
async def test_dual_read_ports(dut):
    """The two read ports see two different registers simultaneously."""
    await start_clock(dut)
    await reset_dut(dut)

    await write_reg(dut, 0x3, 0xAAAA)
    await write_reg(dut, 0xA, 0x5555)

    a, b = await read_regs(dut, 0x3, 0xA)
    assert a == 0xAAAA and b == 0x5555, f"got A={a:#06x} B={b:#06x}"

    # Swap the selects; outputs must swap without a clock edge.
    a, b = await read_regs(dut, 0xA, 0x3)
    assert a == 0x5555 and b == 0xAAAA, f"got A={a:#06x} B={b:#06x}"


@cocotb.test()
async def test_write_enable_gates(dut):
    """A write is ignored while writeback_enable is low."""
    await start_clock(dut)
    await reset_dut(dut)

    await write_reg(dut, 1, 0x1234)

    dut.writeback_enable.value = 0
    dut.writeback_select.value = 1
    dut.writeback_value.value = 0xFFFF
    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")

    a, _ = await read_regs(dut, 1, 1)
    assert a == 0x1234, f"write with enable low changed reg[1]: {a:#06x}"


@cocotb.test()
async def test_random_against_model(dut):
    """Random writes and reads agree with a software shadow model."""
    await start_clock(dut)
    await reset_dut(dut)

    model = [0] * DEPTH
    rng = random.Random(0x5EED)

    for _ in range(200):
        if rng.random() < 0.55:
            addr = rng.randrange(DEPTH)
            value = rng.getrandbits(WIDTH)
            await write_reg(dut, addr, value)
            model[addr] = value
        else:
            addr_a = rng.randrange(DEPTH)
            addr_b = rng.randrange(DEPTH)
            a, b = await read_regs(dut, addr_a, addr_b)
            assert a == model[addr_a], (
                f"read A reg[{addr_a}] {a:#06x} != {model[addr_a]:#06x}"
            )
            assert b == model[addr_b], (
                f"read B reg[{addr_b}] {b:#06x} != {model[addr_b]:#06x}"
            )

    for addr in range(DEPTH):
        a, b = await read_regs(dut, addr, addr)
        assert a == model[addr] and b == model[addr], f"final mismatch at {addr}"
