# 15 - PE16 Minimal Core

Status: proposal, not a decision. This is the implementation-first subset of
[14-pe16-isa.md](14-pe16-isa.md). It keeps the same 16-bit instruction formats
and the same group layout, so a program written for the minimal core runs
unchanged on the full PE16 later.

Goal: a small CPU that can be built, simulated, and tested first. Add the
remaining operations only when a protocol program actually needs them.

Related:

- [10-architecture.md](10-architecture.md)
- [13-sram.md](13-sram.md)
- [14-pe16-isa.md](14-pe16-isa.md) - full proposal and group layout

## Encoding groups

Keep the same groups as the full PE16. Inside a group, the implemented
instructions occupy the low slots and the rest are free slots for any future
instruction in that group. A free slot is not tied to one particular opcode.

| Opcode range | Group | Minimal core |
|---|---|---|
| `0x0`-`0x7` | ALU and immediate | `0x0`-`0x4` used, `0x5`-`0x7` free |
| `0x8`-`0xB` | Memory | all four used |
| `0xC`-`0xE` | Control transfer | all three used |
| `0xF` | System/control | subop `0`-`3` used, `4`-`15` free |

## What is implemented

| Item | Minimal core |
|---|---|
| Registers | 16 x 16-bit, R0-R15 |
| ABI convention | R14 = link register, R15 = stack pointer |
| Zero register | none; use `MOVI rd, 0` or `XOR rd, rd` |
| ALU | ADD, SUB, AND, OR, XOR, MOV, CMP |
| Immediate | ADDI, ORI, MOVI, MOVH |
| Memory | LW, LB, SW, SB |
| Branches | EQ, NE, CS, CC, MI, PL, GE, LT |
| Jumps | JMP, CALL, JR, RET |
| Control | HALT, NOP |
| Flags | Z, N, C, V |
| PC | 16-bit, counts instruction words |
| Data address | 16-bit, byte-addressed, little-endian |
| Instruction | 16-bit fixed word, 4-bit primary opcode |
| Memory | Harvard, separate instruction and data memories |

## Encoding

Same formats as the full PE16:

```text
ALU reg:    [15:12] op=0x0 | [11:8] ra | [7:4] rb | [3:0] funct
ALU imm:    [15:12] op      | [11:8] ra | [7:0] imm8
Memory:     [15:12] op      | [11:8] rt | [7:4] base | [3:0] off4
Branch:     [15:12] op=0xC  | [11:8] cond | [7:0] off8
Jump/Call:  [15:12] op      | [11:0] addr12
Control:    [15:12] op=0xF  | [11:8] subop | [7:4] arg | [3:0] imm4
```

Two-address semantics:

```text
ADD ra, rb      ; ra = ra + rb
ADDI ra, imm8   ; ra = ra + sign_extend(imm8)
```

## Opcode map

| Opcode | Group | Minimal implementation |
|---|---|---|
| `0x0` | ALU reg | ADD, SUB, AND, OR, XOR, MOV, CMP; funct `7`-`15` free |
| `0x1` | ALU imm | `ADDI ra, simm8` |
| `0x2` | ALU imm | `ORI ra, zimm8` |
| `0x3` | ALU imm | `MOVI ra, zimm8` |
| `0x4` | ALU imm | `MOVH ra, imm8` |
| `0x5`-`0x7` | ALU and immediate | free |
| `0x8` | Memory | `LW rt, off4(base)` |
| `0x9` | Memory | `LB rt, off4(base)`, zero-extend |
| `0xA` | Memory | `SW rt, off4(base)` |
| `0xB` | Memory | `SB rt, off4(base)` |
| `0xC` | Branch | Bcc with cond `0`-`7`; cond `8`-`15` free |
| `0xD` | Jump | `JMP addr12` |
| `0xE` | Jump | `CALL addr12` |
| `0xF` | Control | JR, RET, HALT, NOP; subop `4`-`15` free |

Free opcodes and free function values should halt or set an
illegal-instruction flag during bring-up. A NOP fallback hides decoder bugs.

## ALU functions (`op=0x0`)

| funct | Mnemonic | Operation | Flags |
|---:|---|---|---|
| 0 | `ADD ra, rb` | `ra = ra + rb` | Z N C V |
| 1 | `SUB ra, rb` | `ra = ra - rb` | Z N C V |
| 2 | `AND ra, rb` | `ra = ra & rb` | Z N, C=0, V=0 |
| 3 | `OR ra, rb` | `ra = ra \| rb` | Z N, C=0, V=0 |
| 4 | `XOR ra, rb` | `ra = ra ^ rb` | Z N, C=0, V=0 |
| 5 | `MOV ra, rb` | `ra = rb` | none |
| 6 | `CMP ra, rb` | flags from `ra - rb`, no write | Z N C V |
| 7-15 | free | any future ALU operation in this group | - |

Carry convention: `SUB` and `CMP` set C=1 when there is no borrow, meaning
unsigned `ra >= rb`.

## Immediate operations

| Opcode | Mnemonic | Semantics |
|---|---|---|
| `0x1` | `ADDI ra, simm8` | `ra = ra + SE8(imm8)` |
| `0x2` | `ORI ra, zimm8` | `ra = ra \| ZE8(imm8)` |
| `0x3` | `MOVI ra, zimm8` | `ra = ZE8(imm8)` |
| `0x4` | `MOVH ra, imm8` | `ra = {imm8, 8'b0}` |

`ADDI` sign-extends. `ORI` and `MOVI` zero-extend. `MOVH` writes the high byte
and clears the low byte.

Opcodes `0x5`-`0x7` are free slots in the ALU/immediate group. Use them for the
next immediate or shift instruction you need; do not move an implemented
instruction to make room.

## Memory operations

`off4` is signed (-8 to +7).

| Opcode | Mnemonic | Semantics |
|---|---|---|
| `0x8` | `LW rt, off4(base)` | `R[rt] = M16[R[base] + (SE4(off4) << 1)]` |
| `0x9` | `LB rt, off4(base)` | `R[rt] = ZE8(M8[R[base] + SE4(off4)])` |
| `0xA` | `SW rt, off4(base)` | `M16[R[base] + (SE4(off4) << 1)] = R[rt]` |
| `0xB` | `SB rt, off4(base)` | `M8[R[base] + SE4(off4)] = R[rt][7:0]` |

Word accesses ignore address bit 0. Addresses wrap modulo 2^16. Loads and
stores do not change flags. Use `ADDI base, 1` or `ADDI base, 2` to walk
buffers.

## Branches (`op=0xC`)

`[11:8]=cond`, `[7:0]=off8` signed instruction-word offset.

Target = `PC + 1 + SE8(off8)`. Range -128 to +127 instructions.

| cond | Name | Test |
|---:|---|---|
| 0 | `EQ` | Z=1 |
| 1 | `NE` | Z=0 |
| 2 | `CS/HS` | C=1 (unsigned >=) |
| 3 | `CC/LO` | C=0 (unsigned <) |
| 4 | `MI` | N=1 |
| 5 | `PL` | N=0 |
| 6 | `GE` | N==V |
| 7 | `LT` | N!=V |
| 8-15 | free | any future branch condition in this group |

The free condition values can be added by widening the condition decoder. No
encoding changes are needed. For an unconditional relative branch before a
condition is assigned to the free range, use `JMP` (absolute).

## Jumps and calls

| Opcode | Mnemonic | Semantics |
|---|---|---|
| `0xD` | `JMP addr12` | `PC = addr12` |
| `0xE` | `CALL addr12` | `R14 = PC+1`, `PC = addr12` |

`addr12` is an absolute instruction-word address, 0-4095. The actual program
memory depth is a parameter.

`CALL` writes R14. There is no hardware stack in the minimal core. Nested calls
must save R14 manually with `SW`, or add a stack operation later.

## Control (`op=0xF`)

`[11:8]=subop`, `[7:4]=arg`, `[3:0]=imm4`.

| subop | Mnemonic | Semantics |
|---:|---|---|
| 0 | `JR ra` | `PC = R[arg]` |
| 1 | `RET` | `PC = R14` |
| 2 | `HALT` | stop execution, assert done |
| 3 | `NOP` | `PC = PC+1` |
| 4-15 | free | any future system/control operation in this group |

`RET` is equivalent to `JR R14`. Keep it as a separate subop so the assembler
and decoder can treat it as a return.

## Flags and reset

| Flag | Meaning |
|---|---|
| Z | Result is zero |
| N | Result bit 15 |
| C | Carry, or no-borrow for subtract |
| V | Signed overflow |

`ADD`, `ADDI`, `SUB`, `AND`, `OR`, `ORI`, `XOR`, and `CMP` update flags. `MOV`,
`MOVI`, `MOVH`, loads, stores, jumps, calls, `HALT`, and `NOP` do not update
flags. When you add an ALU operation, give it the same flag behavior as its
register counterpart.

Reset (`rst_n`):

- PC = 0.
- Flags = 0.
- Output port = 0.
- Halted = 0.
- GPRs are not guaranteed to be zero; software initializes them.

No hardwired zero register. Clear a register with `MOVI rd, 0` (no flags) or
`XOR rd, rd` (sets Z, C=0, V=0).

## Timing

Assumptions: flip-flop register file (combinational reads, edge writes), 1-cycle
instruction and data SRAM, no deeper pipeline. Only the instruction SRAM fetch
overlaps the current instruction's execute, so simple instructions retire in
1 cycle. The data SRAM is synchronous: address/control are sampled on the rising
edge and read data is valid after that edge; see [13-sram.md](13-sram.md).
Stores complete on that edge; loads write back on the following edge.

| Instruction class | Cycles |
|---|---:|
| ALU reg, ALU imm, MOV | 1 |
| `Bcc` | 1 |
| `JMP`, `CALL`, `JR`, `RET` | 1 |
| `LW`, `LB` | 2 |
| `SW`, `SB` | 1 |
| `HALT`, `NOP` | 1 |

A taken branch is 1 cycle only if the next fetch address (including the branch
target) is selected before the edge; if branch resolution is registered, add 1
cycle to taken branches. If instruction memory is 2-cycle, add one cycle to
every row. If data memory has wait states, add them to the load/store rows.

## Implementation order

Build and verify in this order. Do not add later stages until the current stage
passes simulation.

### Stage 0: datapath and control

- PC, instruction memory, instruction register.
- Decoder for `0x0`, `0x1`, `0x3`, `0xD`, and `0xF` subops `2` and `3`.
- Register file, 16 x 16.
- ALU: ADD, SUB, AND, OR, XOR, MOV, CMP.
- Flags: Z, N, C, V.
- `ADDI`, `MOVI`, `JMP`, `HALT`, `NOP`.
- Test: arithmetic, flags, forward jump, halt.

### Stage 1: data memory

- Add `LW`, `SW`.
- Add byte lanes and `LB`, `SB`.
- Add the memory-mapped I/O decode later; first test plain RAM.
- Test: endianness, signed `off4`, word address bit 0, straight-line copy.

### Stage 2: branches

- Add `Bcc` for cond `0`-`7`.
- Test: forward and backward branches, signed and unsigned compares, loop
  counter with `ADDI rd, -1` followed by `Bcc NE`.

### Stage 3: constants and calls

- Add `MOVH` (`0x4`) and `ORI` (`0x2`) for 16-bit constants and addresses.
- Add `CALL` (`0xE`), `JR` (`0xF` subop `0`), and `RET` (`0xF` subop `1`).
- Test: `MOVH`/`ORI` constant expansion (`LI`), call and return, nested calls
  with manual R14 save.

### Stage 4: add only what the protocol needs

When a program needs another instruction, put it in the next free slot of the
matching group. The full PE16 is one source of candidates, not a reservation
list. Typical additions:

- Another ALU function in `0x0` funct `7`-`15`.
- Another immediate or shift in `0x5`-`0x7`.
- Another branch condition in cond `8`-`15`.
- Another system/control operation in `0xF` subop `4`-`15`.
- Pin, shift, FIFO, or CRC helpers through MMIO first, then as instructions if
  timing requires it.

Do not renumber implemented instructions when adding new ones.

## Minimal assembly examples

Copy eight bytes:

```asm
        MOVI R1, 8          ; count
        MOVI R2, 0x20       ; source
        MOVI R3, 0x40       ; destination
copy:   LB   R4, 0(R2)
        SB   R4, 0(R3)
        ADDI R2, 1
        ADDI R3, 1
        ADDI R1, -1
        Bcc  NE, copy
        HALT
```

`ADDI R1, -1` updates Z, so the branch needs no separate compare.

Load a 16-bit address:

```asm
        MOVH R13, 0x01      ; R13 = 0x0100
        MOVH R1, 0x12
        ORI  R1, 0x34       ; R1 = 0x1234
```

Call and return:

```asm
        MOVH R13, 0x01      ; R13 = 0x0100, pin register
        CALL tx_byte
        HALT
tx_byte:
        MOVI R1, 0x55
        SB   R1, 0(R13)     ; write the pin register through MMIO
        RET
```

## Verification checklist

- After `rst_n`, PC, flags, output port, and halted are defined; GPRs are
  initialized by the test program before use.
- `ADD` and `SUB` flags: zero result, negative result, carry, borrow, signed
  overflow, `0xFFFF + 1`, `0x8000 - 1`.
- `CMP` does not write its destination; `CMP` followed by every implemented
  branch condition behaves correctly.
- `MOV` does not change flags.
- `ADDI` sign-extends; `ORI` and `MOVI` zero-extend; `MOVH` clears the low byte.
- `LW`/`SW` are little-endian and ignore address bit 0.
- `LB` zero-extends; `SB` writes only the low byte.
- `off4` sign-extends for both word and byte accesses.
- Branch target is `PC + 1 + SE8(off8)`; backward and forward offsets work.
- `CALL` writes `PC+1` to R14; `RET` returns to it.
- Free opcodes halt or flag an illegal instruction.
- Compare RTL against a small Python or C model instruction by instruction.

## Full PE16 features not in the minimal core

The full PE16 adds more operations, but their slots are not reserved here. Add
whichever ones a protocol program needs to the next free slot in the matching
group:

- More ALU functions: `ADC`, `SBC`, `TST`, shifts, rotates, `NOT`.
- Immediate shifts and other ALU/immediate instructions.
- More branch conditions: `VS`, `VC`, `HI`, `LS`, `GT`, `LE`, `AL`, `NV`.
- More system/control operations: `JALR`, `CLC`, `SEC`, `CMC`, pin operations,
  `WAITP`, `PUSH`, `POP`.

Add them only after a protocol program shows the need, or when area measurement
shows there is room.

## Open questions

- Is `ORI` worth keeping in the minimal core for 16-bit constants, or should
  `MOVH` plus `ADDI` cover the first programs?
- Is `CALL`/`RET` needed before the first protocol demo, or is `JMP` enough?
- Should free opcodes halt, trap, or execute as NOP during bring-up?
- How large is the first program memory, and does `addr12` need narrowing?
- Does the first protocol need `LB`/`SB`, or are word accesses enough?
