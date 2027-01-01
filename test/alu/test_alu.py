"""Unit tests for the PE16 ALU, including every flag corner case."""

import cocotb
from cocotb.triggers import Timer

ALU_ADD = 0
ALU_SUB = 1
ALU_AND = 2
ALU_OR = 3
ALU_XOR = 4
ALU_MOV = 5
ALU_CMP = 6

# (op, a, b, result, z, n, c, v)
CASES = [
    (ALU_ADD, 0x7FFF, 0x0001, 0x8000, 0, 1, 0, 1),
    (ALU_ADD, 0xFFFF, 0x0001, 0x0000, 1, 0, 1, 0),
    (ALU_ADD, 0x8000, 0x8000, 0x0000, 1, 0, 1, 1),
    (ALU_ADD, 0x1234, 0x4321, 0x5555, 0, 0, 0, 0),
    (ALU_SUB, 0x0000, 0x0001, 0xFFFF, 0, 1, 0, 0),
    (ALU_SUB, 0x0005, 0x0005, 0x0000, 1, 0, 1, 0),
    (ALU_SUB, 0x8000, 0x0001, 0x7FFF, 0, 0, 1, 1),
    (ALU_SUB, 0x0001, 0x0002, 0xFFFF, 0, 1, 0, 0),
    (ALU_AND, 0xF0F0, 0x0F0F, 0x0000, 1, 0, 0, 0),
    (ALU_OR, 0x8000, 0x0000, 0x8000, 0, 1, 0, 0),
    (ALU_XOR, 0xFFFF, 0xFFFF, 0x0000, 1, 0, 0, 0),
    (ALU_MOV, 0x1234, 0xABCD, 0xABCD, 0, 0, 0, 0),
    (ALU_CMP, 0x0002, 0x0001, 0x0001, 0, 0, 1, 0),
    (ALU_CMP, 0x0001, 0x0002, 0xFFFF, 0, 1, 0, 0),
]


@cocotb.test()
async def test_alu_cases(dut):
    for op, a, b, result, z, n, c, v in CASES:
        dut.op.value = op
        dut.a.value = a
        dut.b.value = b
        await Timer(1, unit="ns")

        assert int(dut.result.value) == result, f"op={op} a={a:#06x} b={b:#06x}"
        assert int(dut.z.value) == z, f"Z op={op} a={a:#06x} b={b:#06x}"
        assert int(dut.n.value) == n, f"N op={op} a={a:#06x} b={b:#06x}"
        assert int(dut.c.value) == c, f"C op={op} a={a:#06x} b={b:#06x}"
        assert int(dut.v.value) == v, f"V op={op} a={a:#06x} b={b:#06x}"
