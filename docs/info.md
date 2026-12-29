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
of the last read data. The PE16 uses the same instruction SRAM, data SRAM and register file during execution.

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

The RP2350 is the SPI controller. Connect CS_n to `ui[0]`, SCK to `ui[2]`,
MOSI to `ui[3]`, and MISO to `uo[7]`. MISO is a dedicated output driven low
when deselected; do not tie it to other peripheral outputs. Leave RESTART
(`ui[1]`) low during loading. Reset or restart reruns the destructive SRAM
sweep, so upload only after PASS. After upload and verification, send `04 01` to start the PE16.

## Loading a program

Mode 0, MSB first, eight bits. Hold CS low for the command and all its data;
raise it between commands. A partial byte is discarded, but completed writes
survive CS rising. Keep the 50 MHz core clock running. Start bring-up at 1 MHz
SCK; a silicon maximum has not been characterized.

Reads shift out zero during the command. Unknown registers read zero and ignore
writes. Implemented registers:

| Register | Meaning |
|---|---|
| 0x00–02 | Read-only ID/version: 0x50, 0x45, 0x01 |
| 0x03 | Bit 0: self-test passed, CPU stopped via CONTROL and mailbox idle. Bit 1: sticky loader error (write 2 to clear). |
| 0x04 | CONTROL (write). Bit 0 enables PE16 execution. Reset selects loader mode. |
| 0x10–11 | Low/high bytes of the instruction SRAM **byte** address. |
| 0x12 | Program data port. Every completed data byte advances the byte address. |

### SPI command bytes

Bit 7 selects read (1) or write (0). Bit 6 enables SPI register
auto-increment. Bits 5–0 select the starting register. Each row below shows
one transaction, with the command byte first. All bytes are hexadecimal.

| Command | Operation | MOSI example |
|---|---|---|
| `0x80`, `0x81`, `0x82` | Read ID byte 0, ID byte 1, or version individually | `80 00` returns `50` after the command byte |
| `0xC0` | Read both ID bytes and the version in one transaction | `C0 00 00 00` returns `50 45 01` after the command byte |
| `0x83` | Read loader status | `83 00` |
| `0x04` | Start or stop PE16 | `04 01` starts at word address zero from loader mode. `04 00` stops and releases SRAM to the loader. |
| `0x03` | Clear the sticky loader error by writing bit 1 | `03 02` |
| `0x10`, `0x11` | Write the SRAM byte address low or high byte individually | `10 34` or `11 01` |
| `0x50` | Write both SRAM address bytes, low byte first | `50 34 01` sets the address to `0x0134` |
| `0x90`, `0x91` | Read the SRAM byte address low or high byte individually | `90 00` or `91 00` |
| `0xD0` | Read both SRAM address bytes, low byte first | `D0 00 00` |
| `0x12` | Stream program bytes into instruction SRAM | `12 34 12 CD AB` writes four bytes |
| `0x92` | Stream program bytes out of instruction SRAM | `92 00 00 00 00` reads two bytes, with one turnaround byte before each |

| Command | Payload FIFO operation | MOSI example |
|---|---|---|
| `0x20` | Enqueue bytes in TX for the engine | `20 AA BB` |
| `0xA1` | Dequeue a byte from RX | `A1 00 00 00` |
| `0xA2`, `0xA3` | Read TX or RX occupancy in bytes | `A2 00 00 00` |
| `0x24`, `0x25` | Flush TX or RX independently | `24 01` or `25 01` (any completed data byte triggers the flush) |

Each FIFO read uses three bytes after the command. The first completed byte
requests the operation, the second allows the core-clock mailbox to return
the result, and the third shifts the result out on MISO. Repeat the three
bytes to stream from RX. Raising CS after a completed request leaves that
dequeue committed. To read both levels in one transaction, send `E2` followed
by six zeros. The levels arrive on the third and sixth bytes after the command.

TX and RX each default to 128 bytes. The loader parameter `FIFO_DEPTH` supports
1–255 bytes per queue with the one-byte level registers. Reset empties both.
A full TX queue drops the incoming write, preserves queued data and sets the
sticky error bit. An empty RX read returns zero and leaves the level at zero.
Check RX level to distinguish an empty read from a queued zero byte.
Use the same clocking guidance as for program uploads and check status bit 1
for rejected mailbox accesses. The engine ports use ready/valid on the core clock.

### PE16 payload access

After the self-test passes, upload and verify little-endian 16-bit PE16 words
and send `04 01`. Instruction SRAM belongs to PE16 until the host sends
`04 00`, including after a HALT instruction. Stop before reloading. Starting
again resets the PC and flags. Registers, data SRAM and payload queues retain
their contents across stop/start, so programs must initialize registers they use.

| PE16 byte address | CPU operation | SPI host operation |
|---|---|---|
| `0xFF20` | Load one zero-extended TX byte. An empty queue holds the load until data arrives. | Write payload using `20`. |
| `0xFF22` | Store the low byte to RX. A full queue holds the store until space becomes available. | Read payload using `A1`. |

Both byte and word instructions transfer one FIFO byte at these addresses.
Data SRAM occupies `0x0000–0x03FF`. The CPU can stop while waiting for a FIFO.

### Program upload example

Example MOSI transactions, each under its own CS:

1. Poll `83 00` until MISO returns status 1.
2. Send `50 00 00` to set the start address to zero.
3. Send `12 34 12 CD AB` to write instruction words 0x1234 and 0xABCD.
4. Poll status, rewind with `50 00 00`, and send `92` followed by eight zero
   bytes. MISO after the command is `00 34 00 12 00 CD 00 AB`: **each**
   program byte needs a turnaround byte for the core-clocked SRAM read.

Use increment=0 to stream the same data port; its internal pointer advances
independently. Byte addresses 0–2047 are valid. Overrun does not wrap or
overwrite address zero. A denied write is dropped, a failed read returns zero,
and status bit 1 reports the failure. Clear the error and seek explicitly
before retrying.

Implementation: SCK clocks the shifter and parser. A toggle handshake transfers
one held address/data request at a time into the core clock domain, and returns
the result only after the SRAM access. CS reframes the shifter but does not
cancel a committed request. The SRAM clock is never switched. Before tapeout,
constrain SCK, its I/O timing and the bundled-data crossing paths, and check
reset recovery/removal and post-layout timing; RTL simulation is not timing signoff.

For an RP2350 running MicroPython, copy `tools/rp2350_loader.py` to the MCU.
Configure a `machine.SPI` or `machine.SoftSPI` instance for the wired GPIOs
(polarity=0, phase=0, 8 bits, MSB first), configure CS as an output initially
high, then call `load_program(spi, cs, image)`. It checks the ID, uploads the
raw little-endian instruction bytes, verifies readback, and returns the byte count.
