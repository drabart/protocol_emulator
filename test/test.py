# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.task import bridge, resume
from cocotb.triggers import ClockCycles, Timer

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from rp2350_loader import load_program

# The design sweeps the 1024x16 instruction SRAM (3 cycles/word), the 512x16
# data SRAM (3 cycles/word), then the 16 x 16 register block (2 cycles/entry).
SWEEP_CYCLES = 1024 * 3 + 512 * 3 + 16 * 2
MARGIN = 128


async def reset(dut):
    dut.ena.value = 1
    dut.ui_in.value = 1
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

    # The last read is register 15, which holds {12'hA5C, 4'hF} = 0xa5cf,
    # so the low byte on uio_out is 0xcf.
    assert int(dut.uio_oe.value) == 0xFF
    assert int(dut.uio_out.value) == 0xCF, "register readback low byte"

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


@cocotb.test()
async def test_host_program_loader(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    await reset(dut)
    half = 20

    async def set_cs(level):
        dut.ui_in.value = level
        await Timer(31 if level else 13, unit="ns")
        if level:
            assert bit(dut.uo_out.value, 7) == 0

    async def transfer(outgoing_bytes, partial=0):
        result = []
        assert bit(dut.ui_in.value, 0) == 0
        for outgoing in outgoing_bytes:
            incoming = 0
            for idx in range(7, -1, -1):
                pins = ((outgoing >> idx) & 1) << 3
                dut.ui_in.value = pins
                await Timer(half, unit="ns")
                incoming = (incoming << 1) | bit(dut.uo_out.value, 7)
                dut.ui_in.value = pins | 4
                await Timer(half, unit="ns")
                dut.ui_in.value = pins
            result.append(incoming)
        for _ in range(partial):
            await Timer(half, unit="ns")
            dut.ui_in.value = 4
            await Timer(half, unit="ns")
            dut.ui_in.value = 0
        await Timer(13, unit="ns")
        return result

    async def exchange(command, payload, partial=0):
        await set_cs(0)
        result = await transfer([command, *payload], partial)
        await set_cs(1)
        return result[1:]

    async def seek(offset):
        await exchange(0x50, [offset & 255, offset >> 8])

    async def read(count):
        result = await exchange(0x92, [0] * (2 * count))
        assert result[::2] == [0] * count
        return result[1::2]

    assert await exchange(0xc0, [0] * 3) == [0x50, 0x45, 1]
    await exchange(0x12, [0xff])
    assert await exchange(0x83, [0]) == [2]
    await ClockCycles(dut.clk, SWEEP_CYCLES + MARGIN)
    await exchange(0x03, [2])
    assert await exchange(0x83, [0]) == [1]
    await seek(0xfe)
    image = [0x6d, 0xb4, 0x80, 0x17, 0xf2]
    await exchange(0x12, image, partial=7)
    assert await exchange(0xd0, [0, 0]) == [3, 1]
    await seek(0xff)
    await exchange(0x12, [0x91])
    image[1] = 0x91
    await seek(0xfe)
    assert await read(len(image)) == image
    await seek(2047)
    await exchange(0x12, [0x7e, 0xaa])
    assert await exchange(0x83, [0]) == [3]
    await seek(2047)
    assert await read(2) == [0x7e, 0]
    await seek(0)
    assert await read(2) == [0, 0xa8]
    await exchange(0x03, [2])
    assert await exchange(0x83, [0]) == [1]

    # Load a PE16 program through the same SPI pins and verify it before RUN.
    # MOVH R1,FF; ORI R1,20; LB R2,[R1]; ADDI R2,1; SB R2,[R1+2]; JMP 2
    program = (0x41FF, 0x2120, 0x9210, 0x1201, 0xB212, 0xD002)

    class SimCS:
        value = staticmethod(resume(set_cs))

    class SimSPI:
        @staticmethod
        @resume
        async def write_readinto(outgoing, incoming):
            incoming[:] = bytes(await transfer(outgoing))

    image = bytes((idx * 17 + (idx >> 8)) & 255 for idx in range(2048))
    assert await bridge(load_program)(SimSPI(), SimCS(), image) == len(image)

    code = b"".join(word.to_bytes(2, "little") for word in program)
    assert await bridge(load_program)(SimSPI(), SimCS(), code) == len(code)
    await exchange(0x04, [1])
    await ClockCycles(dut.clk, 16)  # wait on an empty host TX FIFO
    assert await exchange(0xA3, [0] * 3) == [0, 0, 0]

    payload = list(range(130))
    await exchange(0x20, payload)
    await ClockCycles(dut.clk, 16)
    assert await exchange(0xA3, [0] * 3) == [0, 0, 128]
    received = await exchange(0xA1, [0] * (3 * len(payload)))
    assert received[2::3] == [x + 1 for x in payload]
    assert await exchange(0xE2, [0] * 6) == [0] * 6

    await exchange(0x04, [0])
    assert await exchange(0x83, [0]) == [1]
    await seek(0)
    assert bytes(await read(len(code))) == code
