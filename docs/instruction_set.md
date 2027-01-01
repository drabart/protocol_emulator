# PE16 Minimal Instruction Set

Status: proposal, not a decision. This is the implementation-first minimal core.

PE16 is a 16-bit fixed-length, two-address ISA for the programmable protocol
engine. It has 16 registers, separate instruction and data memory, and
byte-addressed data.

- `R0`-`R13`: general purpose
- `R14`: link register (by convention)
- `R15`: stack pointer (by convention)
- No hardwired zero register; clear with `MOVI rd, 0` or `XOR rd, rd`

## Encoding

All instructions are 16 bits. `[15:12]` is the primary opcode.

```text
ALU reg:    [15:12] op=0x0 | [11:8] ra | [7:4] rb | [3:0] funct
ALU imm:    [15:12] op      | [11:8] ra | [7:0] imm8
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

Opcode groups: `0x0`-`0x7` ALU/immediate, `0x8`-`0xB` memory, `0xC`-`0xE`
control transfer, `0xF` system/control. Unused slots are generic free space in
their group; they are not reserved for a specific future instruction.

## Opcode map

| Op | Instruction | Operation |
|---|---|---|
| `0x0` | ALU reg | `funct` 0-6; `7`-`15` free |
| `0x1` | `ADDI ra, simm8` | `ra = ra + SE8(imm8)` |
| `0x2` | `ORI ra, zimm8` | `ra = ra \| ZE8(imm8)` |
| `0x3` | `MOVI ra, zimm8` | `ra = ZE8(imm8)` |
| `0x4` | `MOVH ra, imm8` | `ra = {imm8, 8'b0}` |
| `0x5`-`0x7` | free | ALU/immediate group |
| `0x8` | `LW rt, off4(base)` | 16-bit load |
| `0x9` | `LB rt, off4(base)` | 8-bit load, zero-extended |
| `0xA` | `SW rt, off4(base)` | 16-bit store |
| `0xB` | `SB rt, off4(base)` | 8-bit store |
| `0xC` | `Bcc cond, off8` | cond 0-7; `8`-`15` free |
| `0xD` | `JMP addr12` | absolute word jump |
| `0xE` | `CALL addr12` | `R14 = PC+1`, absolute call |
| `0xF` | Control | `subop` 0-3; `4`-`15` free |

Free opcodes and free function values should halt or raise an illegal-instruction
flag during bring-up.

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
| 7-15 | free | future ALU operations | - |

Carry convention: `SUB` and `CMP` set C=1 when there is no borrow, so unsigned
`ra >= rb`.

## Immediate operations

| Op | Mnemonic | Operation | Flags |
|---|---|---|---|
| `0x1` | `ADDI ra, simm8` | `ra = ra + SE8(imm8)` | as `ADD` |
| `0x2` | `ORI ra, zimm8` | `ra = ra \| ZE8(imm8)` | as `OR` |
| `0x3` | `MOVI ra, zimm8` | `ra = ZE8(imm8)` | none |
| `0x4` | `MOVH ra, imm8` | `ra = {imm8, 8'b0}` | none |

`ADDI` sign-extends `imm8`. `ORI` and `MOVI` zero-extend. `MOVH` writes the high
byte and clears the low byte.

## Memory operations

`off4` is signed (-8 to +7).

| Op | Mnemonic | Operation |
|---|---|---|
| `0x8` | `LW rt, off4(base)` | `R[rt] = M16[R[base] + (SE4(off4) << 1)]` |
| `0x9` | `LB rt, off4(base)` | `R[rt] = ZE8(M8[R[base] + SE4(off4)])` |
| `0xA` | `SW rt, off4(base)` | `M16[R[base] + (SE4(off4) << 1)] = R[rt]` |
| `0xB` | `SB rt, off4(base)` | `M8[R[base] + SE4(off4)] = R[rt][7:0]` |

- Word offsets are scaled by 2; byte offsets are not.
- Word accesses ignore address bit 0.
- Data is little-endian; addresses wrap modulo 2^16.
- `LB` zero-extends; `SB` stores the low 8 bits.
- Loads and stores do not change flags.

## Branches (`op=0xC`)

`[11:8]=cond`, `[7:0]=off8` signed instruction-word offset.

Target = `PC + 1 + SE8(off8)`. Range is -128 to +127 instructions. No delay slot.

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
| 8-15 | free | future branch conditions |

## Jumps and calls

| Op | Mnemonic | Operation |
|---|---|---|
| `0xD` | `JMP addr12` | `PC = addr12` |
| `0xE` | `CALL addr12` | `R14 = PC+1`, `PC = addr12` |

`addr12` is an absolute instruction-word address, 0-4095. `RET` is `JR R14`.
`CALL` writes R14; there is no hardware stack in the minimal core. Nested calls
must save R14 manually with `SW`.

## Control (`op=0xF`)

`[11:8]=subop`, `[7:4]=arg`, `[3:0]=imm4`.

| subop | Mnemonic | Operation |
|---:|---|---|
| 0 | `JR ra` | `PC = R[arg]` |
| 1 | `RET` | `PC = R14` |
| 2 | `HALT` | stop execution, assert done |
| 3 | `NOP` | `PC = PC+1` |
| 4-15 | free | future system/control operations |

`JR` uses `arg` as the register; `imm4` is ignored. `RET`, `HALT`, and `NOP`
ignore their operands. `HALT` freezes the PC and asserts a done/idle output
rather than wrapping.

## Flags

| Flag | Meaning |
|---|---|
| Z | Result is zero |
| N | Result bit 15 |
| C | Carry, or no-borrow for subtract |
| V | Signed overflow |

- `ADD`, `ADDI`, `SUB`, `CMP` update Z N C V.
- `AND`, `OR`, `ORI`, `XOR` set Z N and clear C and V.
- `MOV`, `MOVI`, `MOVH`, loads, stores, jumps, calls, `HALT`, and `NOP` leave
  flags unchanged.
- `CMP` does not write a register.

Reset (`rst_n`): PC=0, flags=0, output port=0, halted=0. GPRs are not
guaranteed to be zero; software initializes every register it reads.
