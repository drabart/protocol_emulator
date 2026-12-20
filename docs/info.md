<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

Toolchain and SRAM bring-up design for the programmable protocol emulator. It
instantiates two IHP SG13G2 SRAM hard macros from the `IHP-Open-PDK` submodule
plus the 16 x 16 register block:

- `sram_prog` - 1024 x 16 instruction memory
- `sram_data` - 512 x 16 data memory
- `registers` - 16 x 16 register block

They are wired into a self-checking sweep, so all three blocks are really used
and cannot be optimized away:

1. Write `{6'h2A, addr}`, read back and compare over 1024 instruction words.
2. Write `{7'h55, addr}`, read back and compare over the 512 data words.
3. Write `{12'hA5C, index}`, read back and compare over the 16 registers.

After the sweeps the result appears on `uo_out`. `uio_out` shows the low byte
of the last read data. The self-test exists only for bring-up; the CPU will
take over these ports later.

Memory sizing options and instructions for adding another block are in
[SRAM.md](SRAM.md).

## How to test

Reset the design, drive `ui_in[1] = 0` and wait about 4700 cycles (one full
pass). The status pins then read:

- `uo_out[0]` BUSY: 0 when the sweeps have finished
- `uo_out[1]` DONE: 1 after a full pass
- `uo_out[2]` ERROR: 0 if all blocks matched
- `uo_out[3]` PASS: 1 when DONE and no ERROR

`uio_oe` is `0xFF`; `uio_out` is the low byte of the last read data (`0xCF`,
from register 15). Drive `ui_in[1] = 1` to restart the sweep.

## External hardware

None.
