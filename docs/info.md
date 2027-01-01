<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

A PE16 16-bit CPU with separate instruction and data memories for the
programmable protocol emulator:

- `sram_prog` - 1024 x 16 instruction memory
- `sram_data` - 512 x 16 data memory
- 16 x 16 register file inside the CPU
- 16-bit ALU with Z/N/C/V flags
- 16-bit PC and one-cycle instruction fetch/execute overlap

The CPU instantiates the instruction and data memory wrappers; those wrappers
contain the SRAM macros. The macros are the SG13G2 macros exposed by the
SG13CMOS5L PDK through the `sg13cmos5l_sram` symlink.

The host loads a program through a byte-wide parallel loader. While
`uio_in[4]` (`LOAD_MODE`) is high, the CPU is held in reset and the loader owns
the instruction memory:

- `ui_in[7:0]` - data byte
- `uio_in[0]` - latch address low byte
- `uio_in[1]` - latch address high bits
- `uio_in[2]` - latch instruction low byte
- `uio_in[3]` - write the instruction word; `ui_in` is the high byte

After `LOAD_MODE` is released, the CPU starts at address 0. The status pins are
`halted`, `illegal`, the CPU state, and `PC[3:0]`. The bidirectional pins become
outputs and expose a selected register byte (`ui_in[3:0]` selects the register,
`ui_in[4]` selects low/high byte).

The PE16 instruction set and encoding are in
[instruction_set.md](instruction_set.md). SRAM sizing is in
[../slop_docs/13-sram.md](../slop_docs/13-sram.md).

## How to test

1. Hold `rst_n` low, assert `LOAD_MODE`, and write instruction words with the
   loader sequence above.
2. Release `LOAD_MODE`.
3. Wait for `uo_out[0]` (`HALTED`) or `uo_out[1]` (`ILLEGAL`).
4. Read CPU state on `uo_out[3:2]`, `PC[3:0]` on `uo_out[7:4]`, and any
   register byte on `uio_out`.

## External hardware

None. The host RP2350 drives the clock, reset, and loader pins.
