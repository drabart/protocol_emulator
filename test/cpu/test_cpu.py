"""PE16 CPU integration tests.

The CPU is loaded through the instruction-memory loader port, then run until
it halts.  Register-file and data-memory contents are checked through the
simulation hierarchy (cocotb + Icarus exposes the unpacked arrays).
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, Timer

# Opcodes
OP_ALU = 0x0
OP_ADDI = 0x1
OP_ORI = 0x2
OP_MOVI = 0x3
OP_MOVH = 0x4
OP_LW = 0x8
OP_LB = 0x9
OP_SW = 0xA
OP_SB = 0xB
OP_BCC = 0xC
OP_JMP = 0xD
OP_CALL = 0xE
OP_CTRL = 0xF

# ALU functions
ALU_ADD = 0
ALU_SUB = 1
ALU_AND = 2
ALU_OR = 3
ALU_XOR = 4
ALU_MOV = 5
ALU_CMP = 6

# Control sub-ops
SYS_JR = 0
SYS_RET = 1
SYS_HALT = 2
SYS_NOP = 3

# Branch conditions
COND_EQ = 0
COND_NE = 1
COND_CS = 2
COND_CC = 3
COND_MI = 4
COND_PL = 5
COND_GE = 6
COND_LT = 7


def alu_reg(ra, rb, funct):
    return (OP_ALU << 12) | (ra << 8) | (rb << 4) | funct


def alu_imm(op, ra, imm8):
    return (op << 12) | (ra << 8) | (imm8 & 0xFF)


def mem(op, rt, base, off4):
    return (op << 12) | (rt << 8) | (base << 4) | (off4 & 0xF)


def branch(cond, off8):
    return (OP_BCC << 12) | (cond << 8) | (off8 & 0xFF)


def jump(op, addr12):
    return (op << 12) | (addr12 & 0xFFF)


def ctrl(subop, arg=0, imm4=0):
    return (OP_CTRL << 12) | (subop << 8) | (arg << 4) | (imm4 & 0xF)


async def reset_and_load(dut, words):
    """Hold the CPU in reset and write the program through the loader port."""
    dut.rst_n.value = 0
    dut.loader_en.value = 0
    dut.loader_we.value = 0
    dut.loader_re.value = 0
    dut.loader_addr.value = 0
    dut.loader_wdata.value = 0
    await ClockCycles(dut.clk, 4)

    dut.loader_en.value = 1
    dut.loader_we.value = 1
    for addr, word in enumerate(words):
        dut.loader_addr.value = addr
        dut.loader_wdata.value = word
        await RisingEdge(dut.clk)

    dut.loader_en.value = 0
    dut.loader_we.value = 0
    await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


async def run_until_halt(dut, limit=500):
    for _ in range(limit):
        await RisingEdge(dut.clk)
        if int(dut.halted.value):
            # Let registered outputs settle.
            await ClockCycles(dut.clk, 2)
            return
    raise AssertionError("CPU did not halt within the cycle limit")


async def read_reg(dut, index):
    dut.dbg_reg_sel.value = index
    await Timer(1, unit="ns")
    return int(dut.dbg_reg_val.value)


async def count_cycles_to_halt(dut, limit=100):
    """Count executed instruction cycles after reset_and_load() returns."""
    for cycles in range(1, limit + 1):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        if int(dut.halted.value):
            return cycles
    raise AssertionError("CPU did not halt within the cycle limit")


@cocotb.test()
async def test_halt(dut):
    """Minimal fetch/decode/control path: NOP then HALT."""
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    await reset_and_load(dut, [ctrl(SYS_NOP), ctrl(SYS_HALT)])
    await run_until_halt(dut)

    assert int(dut.halted.value) == 1, "halted not asserted"
    assert int(dut.illegal.value) == 0, "NOP/HALT flagged illegal"


@cocotb.test()
async def test_illegal_instruction(dut):
    """A free opcode must halt and set the illegal flag."""
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    # Opcode 0x7 is a free slot in the ALU/immediate group.
    await reset_and_load(dut, [0x7000])
    await run_until_halt(dut)

    assert int(dut.halted.value) == 1, "halted not asserted"
    assert int(dut.illegal.value) == 1, "illegal instruction not flagged"


@cocotb.test()
async def test_cycle_counts(dut):
    """Normal instructions retire in one cycle; a load takes two."""
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    # Three non-load instructions: one cycle each.
    await reset_and_load(dut, [
        alu_imm(OP_MOVI, 1, 1),
        alu_imm(OP_MOVI, 2, 2),
        ctrl(SYS_HALT),
    ])
    assert await count_cycles_to_halt(dut) == 3, "non-load instruction count"

    # MOVI, LW, HALT: the load blocks for one extra cycle.
    await reset_and_load(dut, [
        alu_imm(OP_MOVI, 1, 0x20),
        mem(OP_LW, 2, 1, 0),
        ctrl(SYS_HALT),
    ])
    assert await count_cycles_to_halt(dut) == 4, "load instruction count"


@cocotb.test()
async def test_alu_memory_flow(dut):
    """Exercise immediates, branch, load/store, call/return and flags."""
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    program = [
        alu_imm(OP_MOVI, 1, 0x12),     # 0: R1 = 0x0012
        alu_imm(OP_MOVH, 1, 0x34),     # 1: R1 = 0x3400
        alu_imm(OP_ORI, 1, 0x13),      # 2: R1 = 0x3413
        alu_imm(OP_MOVI, 10, 0xCD),    # 3: R10 = 0x00CD
        alu_imm(OP_MOVH, 10, 0xAB),    # 4: R10 = 0xAB00
        alu_imm(OP_ORI, 10, 0xCD),     # 5: R10 = 0xABCD
        alu_imm(OP_MOVI, 2, 0x00),     # 6: R2 = 0
        alu_reg(2, 2, ALU_XOR),        # 7: R2 = 0, Z=1
        branch(COND_EQ, 2),            # 8: skip 9,10
        alu_imm(OP_MOVI, 8, 0xAA),     # 9: skipped
        alu_imm(OP_MOVI, 9, 0xBB),     # 10: skipped
        alu_imm(OP_MOVI, 3, 0x20),     # 11: R3 = byte address 0x20
        mem(OP_SW, 1, 3, 0),           # 12: M16[0x20] = 0x3413
        mem(OP_LW, 4, 3, 0),           # 13: R4 = 0x3413
        mem(OP_SB, 10, 3, 1),          # 14: M8[0x21] = 0xAB
        mem(OP_LB, 5, 3, 1),           # 15: R5 = 0x00AB
        mem(OP_LB, 7, 3, 0),           # 16: R7 = 0x0013
        mem(OP_LW, 13, 3, 0),          # 17: R13 = 0xAB13
        alu_imm(OP_MOVI, 11, 5),       # 18: R11 = 5
        alu_imm(OP_ADDI, 11, -2),      # 19: R11 = 3
        alu_imm(OP_MOVI, 12, 0x34),    # 20: R12 = 0x0034
        alu_imm(OP_MOVH, 12, 0x12),    # 21: R12 = 0x1200
        alu_imm(OP_ORI, 12, 0x56),     # 22: R12 = 0x1256
        jump(OP_CALL, 26),             # 23: R14 = 24, PC = 26
        jump(OP_JMP, 28),              # 24: after return, go to 28
        ctrl(SYS_NOP),                 # 25
        alu_imm(OP_MOVI, 6, 0x55),     # 26
        ctrl(SYS_RET),                 # 27: PC = R14 = 24
        ctrl(SYS_HALT),                # 28
    ]

    await reset_and_load(dut, program)
    await run_until_halt(dut)

    assert int(dut.halted.value) == 1, "halted not asserted"
    assert int(dut.illegal.value) == 0, "illegal instruction"

    assert await read_reg(dut, 1) == 0x3413, "R1 immediate/MOVH/ORI"
    assert await read_reg(dut, 2) == 0x0000, "R2 XOR"
    assert await read_reg(dut, 3) == 0x0020, "R3 base address"
    assert await read_reg(dut, 4) == 0x3413, "R4 word load"
    assert await read_reg(dut, 5) == 0x00AB, "R5 byte load, high lane"
    assert await read_reg(dut, 6) == 0x0055, "R6 subroutine"
    assert await read_reg(dut, 7) == 0x0013, "R7 byte load, low lane"
    assert await read_reg(dut, 8) == 0x0000, "R8 should have been skipped"
    assert await read_reg(dut, 9) == 0x0000, "R9 should have been skipped"
    assert await read_reg(dut, 10) == 0xABCD, "R10 constant"
    assert await read_reg(dut, 11) == 0x0003, "R11 ADDI with negative immediate"
    assert await read_reg(dut, 12) == 0x1256, "R12 MOVH/ORI"
    assert await read_reg(dut, 13) == 0xAB13, "R13 word after byte store"
    assert await read_reg(dut, 14) == 0x0018, "R14 CALL link"


@cocotb.test()
async def test_branch_conditions(dut):
    """Exercise all eight PE16 branch conditions and JR."""
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    program = [
        alu_imm(OP_MOVI, 1, 5),        # 0
        alu_imm(OP_MOVI, 2, 3),        # 1
        alu_reg(1, 2, ALU_CMP),        # 2: 5-3, C=1 Z=0 N=0 V=0
        branch(COND_CS, 2),            # 3: CS taken -> 6
        alu_imm(OP_MOVI, 8, 0x11),     # 4: skipped
        alu_imm(OP_MOVI, 8, 0x22),     # 5: skipped
        branch(COND_CC, 2),            # 6: CC not taken -> run 7,8
        alu_imm(OP_MOVI, 9, 0x33),     # 7
        alu_imm(OP_MOVI, 9, 0x44),     # 8
        branch(COND_NE, 2),            # 9: NE taken -> 12
        alu_imm(OP_MOVI, 10, 0x55),    # 10: skipped
        alu_imm(OP_MOVI, 10, 0x66),    # 11: skipped
        branch(COND_EQ, 2),            # 12: EQ not taken -> run 13,14
        alu_imm(OP_MOVI, 11, 0x77),    # 13
        alu_imm(OP_MOVI, 11, 0x88),    # 14
        alu_reg(2, 1, ALU_CMP),        # 15: 3-5, C=0 N=1 Z=0 V=0
        branch(COND_CC, 2),            # 16: CC taken -> 19
        alu_imm(OP_MOVI, 12, 0x99),    # 17: skipped
        alu_imm(OP_MOVI, 12, 0xAA),    # 18: skipped
        branch(COND_MI, 2),            # 19: MI taken -> 22
        alu_imm(OP_MOVI, 13, 0xBB),    # 20: skipped
        alu_imm(OP_MOVI, 13, 0xCC),    # 21: skipped
        branch(COND_PL, 2),            # 22: PL not taken -> run 23,24
        alu_imm(OP_MOVI, 14, 0xDD),    # 23
        alu_imm(OP_MOVI, 14, 0xEE),    # 24
        branch(COND_LT, 2),            # 25: LT taken -> 28
        alu_imm(OP_MOVI, 15, 0x11),    # 26: skipped
        alu_imm(OP_MOVI, 15, 0x22),    # 27: skipped
        branch(COND_GE, 2),            # 28: GE not taken -> run 29,30
        alu_imm(OP_MOVI, 7, 0x33),     # 29
        alu_imm(OP_MOVI, 7, 0x44),     # 30
        alu_imm(OP_MOVI, 6, 35),       # 31: JR target
        ctrl(SYS_JR, 6),               # 32: PC = R6 = 35
        alu_imm(OP_MOVI, 7, 0xFF),     # 33: must be skipped
        ctrl(SYS_HALT),                # 34
        ctrl(SYS_HALT),                # 35
    ]

    await reset_and_load(dut, program)
    await run_until_halt(dut)

    assert int(dut.illegal.value) == 0, "illegal instruction"
    assert await read_reg(dut, 8) == 0x0000, "CS taken / skip"
    assert await read_reg(dut, 9) == 0x0044, "CC not taken / fall through"
    assert await read_reg(dut, 10) == 0x0000, "NE taken / skip"
    assert await read_reg(dut, 11) == 0x0088, "EQ not taken / fall through"
    assert await read_reg(dut, 12) == 0x0000, "CC taken / skip"
    assert await read_reg(dut, 13) == 0x0000, "MI taken / skip"
    assert await read_reg(dut, 14) == 0x00EE, "PL not taken / fall through"
    assert await read_reg(dut, 15) == 0x0000, "LT taken / skip"
    assert await read_reg(dut, 7) == 0x0044, "GE not taken / JR skip"
