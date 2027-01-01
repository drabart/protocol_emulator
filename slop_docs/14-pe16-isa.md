# 14 - PE16: Two-Address 16-Bit ISA Proposal

Status: proposal, not a decision. This file records a concrete ISA shape for
discussion. The hard constraints are in `CLAUDE.md`; the architecture options
are in `10-architecture.md`; memory options are in `13-sram.md`.

PE16 is a small, fixed-length, two-address ISA for the programmable protocol
engine. It assumes a 16-bit datapath, 16 registers, 16-bit fixed instructions,
a separate instruction memory, and byte-addressed data memory.

Related:

- [10-architecture.md](10-architecture.md)
- [13-sram.md](13-sram.md)
- [15-pe16-minimal.md](15-pe16-minimal.md) - implementation-first subset

## Goals

- Small enough to fit the Tiny Tapeout area budget with the host SPI block and
  protocol helpers.
- Deterministic, no multi-stage pipeline, no cache, no exceptions in the base core.
- Easy to decode and verify.
- Generic primitives only; no protocol-specific instructions.
- Room to grow: unused slots stay free inside their instruction group.

## Encoding groups

The opcode space is grouped by kind. Keep the groups when adding instructions;
do not scatter a new instruction into an unrelated group.

| Opcode range | Group | Purpose |
|---|---|---|
| `0x0`-`0x7` | ALU and immediate | register ALU, immediates, shifts |
| `0x8`-`0xB` | Memory | loads and stores |
| `0xC`-`0xE` | Control transfer | branches, jumps, calls |
| `0xF` | System/control | register jumps, halt, pin and stack operations |

Inside a group, a free slot is a generic reservation for some future
instruction in that group. It is not reserved for one specific opcode that
someone has already imagined. A group may also end with a reserved tail, such
as the unused shift functions, which is just free space in that group.

## Programmer's model

| Item | Definition |
|---|---|
| Registers | 16 x 16-bit, R0-R15, all writable |
| ABI convention | R14 = link register (LR), R15 = stack pointer (SP) |
| General registers | R0-R13 (14 registers) when calls/stack are used |
| Zero register | None hardwired; use `MOVI rd, 0` or `XOR rd, rd` |
| ALU | 16-bit add/sub/logic/shift; flags Z, N, C, V |
| PC | 16-bit, counts 16-bit instruction words; low 12 bits used by absolute jumps |
| Data address | 16-bit, byte-addressed, little-endian |
| Instruction | 16-bit fixed word, 4-bit primary opcode |
| Memory | Harvard: separate instruction and data memories |
| Instruction memory | 16-bit words, word-addressed, depth parameterized |
| Reset | `rst_n`: PC=0, flags=0, output port=0, halted=0 |

R14 and R15 are conventions, not hardwired. If a program does not use calls or
a stack, they are ordinary registers. `CALL` and `JALR` write R14. `PUSH` and
`POP` use R15.

Reset does not guarantee GPR contents. The program must initialize every
register it reads. This matches the rule that ASIC flops do not start at zero.

## Instruction formats

All instructions are 16 bits. The primary opcode is in the top nibble, which
keeps decode simple in both Verilog and an assembler.

```text
ALU reg:    [15:12] op=0x0 | [11:8] ra | [7:4] rb | [3:0] funct
ALU imm:    [15:12] op      | [11:8] ra | [7:0] imm8
Shift imm:  [15:12] op=0x7  | [11:8] ra | [7:4] funct | [3:0] imm4
Memory:     [15:12] op      | [11:8] rt | [7:4] base | [3:0] off4
Branch:     [15:12] op=0xC  | [11:8] cond | [7:0] off8
Jump/Call:  [15:12] op      | [11:0] addr12
Control:    [15:12] op=0xF  | [11:8] subop | [7:4] arg | [3:0] imm4
```

Two-address ALU means the destination is also the first source:

```text
ADD ra, rb      ; ra = ra + rb
ADDI ra, imm8   ; ra = ra + sign_extend(imm8)
```

## Opcode map

| Opcode | Format | Mnemonic | Semantics |
|---|---|---|---|
| `0x0` | ALU reg | `ADD/SUB/AND/...` | see ALU table |
| `0x1` | ALU imm | `ADDI ra, simm8` | `ra = ra + SE8(imm8)` |
| `0x2` | ALU imm | `ORI ra, zimm8` | `ra = ra \| ZE8(imm8)` |
| `0x3` | ALU imm | `MOVI ra, zimm8` | `ra = ZE8(imm8)` |
| `0x4` | ALU imm | `MOVH ra, imm8` | `ra = {imm8, 8'b0}` |
| `0x5` | ALU imm | `ANDI ra, zimm8` | `ra = ra & ZE8(imm8)` |
| `0x6` | ALU imm | `CMPI ra, simm8` | flags from `ra - SE8(imm8)`, no write |
| `0x7` | Shift imm | `LSLI/LSRI/ASRI/ROLI/RORI` | shift by `imm4` |
| `0x8` | Memory | `LW rt, off4(base)` | 16-bit load |
| `0x9` | Memory | `LB rt, off4(base)` | 8-bit load, zero-extended |
| `0xA` | Memory | `SW rt, off4(base)` | 16-bit store |
| `0xB` | Memory | `SB rt, off4(base)` | 8-bit store |
| `0xC` | Branch | `Bcc cond, off8` | conditional branch |
| `0xD` | Jump | `JMP addr12` | absolute word jump |
| `0xE` | Jump | `CALL addr12` | `R14 = PC+1`, absolute call |
| `0xF` | Control | `JR/RET/PUSH/...` | see control table |

There is no `XORI` and no signed-byte load in the base set. Both can be
synthesized: `XOR` with a register, or `LB; LSLI 8; ASRI 8`.

## ALU functions (`op=0x0`)

`[11:8]=ra`, `[7:4]=rb`, `[3:0]=funct`.

| funct | Mnemonic | Operation | Flags |
|---:|---|---|---|
| 0 | `ADD ra, rb` | `ra = ra + rb` | Z N C V |
| 1 | `SUB ra, rb` | `ra = ra - rb` | Z N C V |
| 2 | `AND ra, rb` | `ra = ra & rb` | Z N, C=0, V=0 |
| 3 | `OR ra, rb` | `ra = ra \| rb` | Z N, C=0, V=0 |
| 4 | `XOR ra, rb` | `ra = ra ^ rb` | Z N, C=0, V=0 |
| 5 | `MOV ra, rb` | `ra = rb` | none |
| 6 | `CMP ra, rb` | flags from `ra - rb`, no write | Z N C V |
| 7 | `ADC ra, rb` | `ra = ra + rb + C` | Z N C V |
| 8 | `SBC ra, rb` | `ra = ra - rb - (1-C)` | Z N C V |
| 9 | `TST ra, rb` | flags from `ra & rb`, no write | Z N, C=0, V=0 |
| 10 | `LSL ra, rb` | `ra = ra << (rb & 15)` | Z N C, V=0 |
| 11 | `LSR ra, rb` | logical right shift | Z N C, V=0 |
| 12 | `ASR ra, rb` | arithmetic right shift | Z N C, V=0 |
| 13 | `ROL ra, rb` | rotate left | Z N C, V=0 |
| 14 | `ROR ra, rb` | rotate right | Z N C, V=0 |
| 15 | `NOT ra` | `ra = ~ra` (rb ignored) | Z N; C,V unchanged |

The minimal core implements funct 0-6. The remaining funct values are a
generic reserved tail for more ALU operations in this group.

Carry convention: `SUB` and `CMP` set C=1 when there is no borrow, meaning
unsigned `ra >= rb`. `SBC` subtracts `1-C`, so a multiword subtract works with
the same C polarity.

`ROL` sets C to the bit shifted out of bit 15 on the last step. `ROR` sets C to
the bit shifted out of bit 0 on the last step. For a shift amount of zero, C is
unchanged.

## Shift-immediate functions (`op=0x7`)

`[11:8]=ra`, `[7:4]=funct`, `[3:0]=imm4` (0-15).

| funct | Mnemonic |
|---:|---|
| 0 | `LSLI ra, imm4` |
| 1 | `LSRI ra, imm4` |
| 2 | `ASRI ra, imm4` |
| 3 | `ROLI ra, imm4` |
| 4 | `RORI ra, imm4` |
| 5-15 | reserved for future shift-group functions |

Shift-by-zero leaves C unchanged. Otherwise C is the last bit shifted out,
Z and N come from the result, and V=0.

## Branch conditions (`op=0xC`)

`[11:8]=cond`, `[7:0]=off8` signed instruction-word offset.

Target = `PC + 1 + SE8(off8)`. Range is -128 to +127 instructions. There is no
delay slot.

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
| 8 | `VS` | V=1 |
| 9 | `VC` | V=0 |
| 10 | `HI` | C=1 and Z=0 (unsigned >) |
| 11 | `LS` | C=0 or Z=1 (unsigned <=) |
| 12 | `GT` | Z=0 and N==V |
| 13 | `LE` | Z=1 or N!=V |
| 14 | `AL` | always |
| 15 | `NV` | never |

The minimal core implements cond 0-7. Conditions 8-15 are a generic reserved
tail for more branch conditions in this group.

## Memory operations

`off4` is signed (-8 to +7).

- `LW` and `SW`: word offset. Address = `R[base] + (SE4(off4) << 1)`, range
  -16 to +14 bytes. Address bit 0 is ignored for word accesses.
- `LB` and `SB`: byte offset. Address = `R[base] + SE4(off4)`, range -8 to +7
  bytes.
- Effective addresses wrap modulo 2^16.
- `LB` zero-extends into the 16-bit destination.
- `SB` stores the low 8 bits of the source.
- Loads and stores do not modify flags.
- Memory-mapped I/O uses the same instructions and the same timing.

The small offset is deliberate. A base pointer plus `ADDI base, 1` or
`ADDI base, 2` walks a buffer. If larger offsets are needed later, add an
absolute load/store or a wider memory format; do not widen the base format.

## Jump and call

| Opcode | Mnemonic | Semantics |
|---|---|---|
| `0xD` | `JMP addr12` | `PC = addr12` |
| `0xE` | `CALL addr12` | `R14 = PC+1`, `PC = addr12` |

`addr12` is an absolute instruction-word address, 0-4095. The actual program
memory depth is a parameter; the assembler checks the range.

`CALL` uses R14 as the link register. Nested calls must save R14, either with
`PUSH R14` or with a manual store to the stack. `RET` is `JR R14`.

## Control group (`op=0xF`)

`[11:8]=subop`, `[7:4]=arg`, `[3:0]=imm4`.

| subop | Mnemonic | Semantics |
|---:|---|---|
| 0 | `JR ra` | `PC = R[arg]` |
| 1 | `RET` | `PC = R14` |
| 2 | `HALT` | stop execution, assert done |
| 3 | `NOP` | `PC = PC+1` |
| 4 | `JALR ra` | `R14 = PC+1`, `PC = R[arg]` |
| 5 | `CLC` | C=0 |
| 6 | `SEC` | C=1 |
| 7 | `CMC` | C=~C |
| 8 | `SETP mask8` | `out_pins = out_pins \| mask8` |
| 9 | `CLRP mask8` | `out_pins = out_pins & ~mask8` |
| 10 | `TGLP mask8` | `out_pins = out_pins ^ mask8` |
| 11 | `INP ra` | `R[arg] = ZE8(input_pins)` |
| 12 | `OUTP ra` | `out_pins = R[arg][7:0]` |
| 13 | `WAITP pin/level` | wait until `input_pins[pin] == level` |
| 14 | `PUSH ra` | `R15 = R15 - 2`, `M16[R15] = R[arg]` |
| 15 | `POP ra` | `R[arg] = M16[R15]`, `R15 = R15 + 2` |

Field use by subop:

- `JR`, `JALR`, `PUSH`, `POP`: `arg` is the register; `imm4` is ignored.
- `SETP`, `CLRP`, `TGLP`: `mask8 = {arg, imm4}`.
- `INP`, `OUTP`: `arg` is the register; `imm4` is ignored.
- `WAITP`: `imm4 = {level, pin[2:0]}`; `arg` is ignored.
- `RET`, `HALT`, `NOP`, `CLC`, `SEC`, `CMC`: all operand fields ignored.

The minimal core implements subop 0-3. Subops 4-15 are a generic reserved tail
for more system/control operations in this group.

`HALT` behavior is implementation-defined: freeze the PC and assert a done or
idle output, or spin on a NOP. Do not silently wrap the PC.

`PUSH` and `POP` are optional in a minimal implementation. If omitted, use R15
and `SW`/`LW` in software.

Interrupts are not part of the base ISA. If needed, add one IRQ input, an
interrupt-enable bit, and a fixed vector; poll MMIO flags until then.

## Flags

| Flag | Meaning |
|---|---|
| Z | Result is zero |
| N | Result bit 15 |
| C | Carry, or no-borrow for subtract |
| V | Signed overflow |

Instructions that do not write a result do not change flags, except `CMP`,
`CMPI`, `TST`, and `CLC`/`SEC`/`CMC`. `ADDI`, `ANDI`, `ORI`, and `CMPI` update
flags like `ADD`, `AND`, `OR`, and `CMP` respectively. `MOVI` and `MOVH` do not
change flags. Loads, stores, moves, jumps, calls, and pin operations leave flags
unchanged.

## Reset and memory map

Reset (`rst_n`):

- PC = 0.
- Flags = 0.
- Output port = 0.
- Halted = 0.
- GPRs are not guaranteed to be zero; software initializes them.

Suggested data memory map, all byte addresses:

| Range | Use |
|---|---|
| `0x0000`-`RAM_TOP` | Data RAM, parameterized |
| `0x0100`-`0x010F` | Pin direction, output, input, set/clear/toggle |
| `0x0110`-`0x011F` | Shift register data, control, status |
| `0x0120`-`0x012F` | TX/RX FIFO data and status |
| `0x0130`-`0x013F` | CRC data, polynomial/control, result |
| `0x0140`-`0x014F` | Timer, clock divider |
| `0x0150`-`0x015F` | IRQ flags and enables |

The exact map is a proposal. Keep frequently used registers within a 16-byte
window so a base register plus `off4` reaches them. Use `MOVH` and `ORI` to
build the base address.

## Timing

Assumptions:

- Register file: 16 x 16 flip-flop block, combinational reads, writes on the
  rising edge; no register wait states.
- Instruction memory: 16-bit words, 1-cycle synchronous read. The next
  instruction fetch overlaps the current instruction, so simple instructions
  retire in 1 cycle.
- Data memory: 1-cycle access. The SRAM is synchronous: address/control are
  sampled on the rising edge and read data is valid after that edge; see
  [13-sram.md](13-sram.md). Stores complete on that edge; loads write back on
  the following edge.
- No deeper pipeline: only the instruction SRAM fetch overlaps the current
  instruction's execute. No delay slots, no cache. Loads stall one cycle and are
  not forwarded.

| Instruction class | Cycles |
|---|---:|
| ALU reg, ALU imm, MOV, shift, CMP, TST, NOT | 1 |
| `Bcc` | 1 |
| `JMP`, `CALL`, `JR`, `JALR`, `RET` | 1 |
| `LW`, `LB` | 2 |
| `SW`, `SB` | 1 |
| `SETP`, `CLRP`, `TGLP`, `INP`, `OUTP` | 1 |
| `WAITP` | 1 + wait cycles |
| `PUSH` | 1 |
| `POP` | 2 |
| `HALT`, `NOP`, `CLC`, `SEC`, `CMC` | 1 |

A taken branch is 1 cycle only if the next fetch address (including the branch
target) is selected before the edge; if branch resolution is registered, add 1
cycle to taken branches. If the instruction memory is 2-cycle, add one cycle to
every row. If data memory has wait states, add them to the load/store and
`PUSH`/`POP` rows.

At 50 MHz, 1-cycle instructions give up to about 50 MIPS; loads take 2 cycles.
That is comfortable for UART, SPI, I2C, PS/2, JTAG, SWD, CAN, and USB low-speed.
10BASE-T remains the tight case and still argues for hardware shift/FIFO/CRC
helpers.

## Assembly examples

Load a 16-bit constant:

```asm
        MOVH R13, 0x01      ; R13 = 0x0100
        ORI  R13, 0x00      ; low byte, if needed
        MOVH R1, 0x12
        ORI  R1, 0x34       ; R1 = 0x1234
```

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

Call a subroutine:

```asm
        CALL tx_byte
        JMP  done
tx_byte:
        PUSH R14            ; only if nested
        OUTP R1
        POP  R14
        RET
done:   HALT
```

Wait for a pin level and drive pins:

```asm
        WAITP 0x08          ; level=1, pin=0
        SETP  0x01          ; set pin 0
        CLRP  0x02          ; clear pin 1
        TGLP  0x80          ; toggle pin 7
```

## Pseudo-instructions

| Pseudo | Expansion |
|---|---|
| `LI rd, imm16` | `MOVH rd, hi8` then `ORI rd, lo8` as needed |
| `CLR rd` | `MOVI rd, 0` (no flags) or `XOR rd, rd` (sets flags) |
| `INC rd` | `ADDI rd, 1` |
| `DEC rd` | `ADDI rd, -1` |
| `RET` | `JR R14` |
| `NOP` | `NOP` |
| `BEQ label` | `Bcc EQ, label` |
| `BNE label` | `Bcc NE, label` |

`LI` rules:

- High byte zero: `MOVI rd, low8`.
- Low byte zero: `MOVH rd, high8`.
- Both bytes nonzero: `MOVH rd, high8`, then `ORI rd, low8`.
- `0x0000`: `MOVI rd, 0` or `XOR rd, rd`.

## Implementation notes

- Register file: 16 x 16 = 256 flops, two read ports, one write port, 16:1 read
  muxes. This is about twice the flops of an 8-register file and has wider
  muxes, but saves spills and instructions.
- No hardwired zero register. `MOV` and `CMPI` cover the cases where a zero
  register is normally used.
- ALU: shared 16-bit adder/subtractor, logic unit, and shifter. A 16-bit barrel
  shifter is a few stages; if area is tight, start with immediate shifts only
  or an iterative shifter and accept extra cycles.
- Decode: 4-bit opcode to 16 classes, 4-bit `funct` to ALU operation. This is a
  small PLA or case statement.
- PC: 16-bit register; only low 12 bits reach the absolute jump/call path.
  Parameterize the actual instruction memory depth.
- Data memory: byte-addressed; word accesses ignore address bit 0. Document
  whether RAM is inferred flops, inferred SRAM, or an IHP macro; see
  `13-sram.md`.
- Instruction memory: word-addressed; keep it separate from data memory so
  fetch is one cycle.
- Reserved opcodes and `funct` values should halt or raise an illegal-instruction
  flag during bring-up. Do not silently execute them as NOPs in production.

## Area and shrink order

If the full PE16 is too large, remove features in this order:

1. `PUSH`/`POP` (use software stack sequences).
2. `ADC`/`SBC`, `TST`, `NOT` (software sequences).
3. Rotates (use shifts and masks).
4. Variable shifts (use immediate shifts or hardware shift registers).
5. Some branch conditions (keep EQ, NE, CS, CC, GE, LT).
6. `MOVH`/`ORI` constant building (use a literal pool).
7. Pin operations (move them to MMIO only).
8. Reduce instruction memory depth and data RAM size.

Do not shrink by removing `LW`/`SW`, `LB`/`SB`, `JMP`, `Bcc`, `ADDI`, `MOVI`,
or `MOV`; those are the minimum useful core.

## Open questions

- Is 16 registers worth the wider register file and muxes versus 8 registers?
- Is a 4-bit signed memory offset enough, or is an absolute load/store needed?
- Is `MOVH` + `ORI` enough for constants, or is a two-word `MOVI16` wanted?
- Should `CALL` push the return address automatically, or keep R14 as a link
  register?
- Are hardware `PUSH`/`POP` worth the extra memory cycles and control states?
- Is a signed byte load needed, or is `LB` zero-extend plus shifts enough?
- Should reserved opcodes halt, trap, or execute as NOP during bring-up?
- Does the protocol engine need interrupts, or is MMIO polling enough?
