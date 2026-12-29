# 04 - Host SPI Interface (Draft)

For the implemented loader and payload FIFO registers, pinout and read timing, see
[the project datasheet](../docs/info.md#loading-a-program). The remaining
registers and speed targets below are proposals.

This is the proposed fixed interface between the RP2350 and the ASIC. It is not
final. The goal is a low-pin, simple, reasonably fast link for program loading
and payload streaming.

## Why SPI

- Four pins mandatory, five with an optional interrupt.
- Full duplex.
- 25-50 MHz gives roughly 3-6 MB/s, enough for 10BASE-T and low-speed USB.
- Easy on the RP2350 (hardware SPI or PIO).
- Easy on the ASIC (shift register plus FIFOs).
- Much faster than I2C or UART at the same pin count.

## Pins

| Signal | Direction | Description |
|---|---|---|
| CS | RP2350 to ASIC | Chip select, active low |
| SCK | RP2350 to ASIC | SPI clock |
| MOSI | RP2350 to ASIC | Master out, slave in |
| MISO | ASIC to RP2350 | Master in, slave out |
| IRQ | ASIC to RP2350 | Optional ready/interrupt, active high |

The ASIC is the SPI slave. The RP2350 is the SPI master.

Minimum: 4 pins.
With IRQ: 5 pins.
3-wire alternative: CS, SCK, and one bidirectional data pin, but full-duplex
4-wire is simpler.

## SPI settings

- Mode 0: CPOL = 0, CPHA = 0.
- MSB first.
- 8-bit words.
- CS active low.
- SCK: 25 MHz recommended, 50 MHz upper target.
- The ASIC samples MOSI on the rising edge of SCK.
- The ASIC drives MISO on the falling edge of SCK.
- CS must go high between transactions unless burst mode is intended.
- The host may hold CS low for a burst.

## Transaction format

Every transaction begins with one command byte on MOSI.

```
bit 7   1 = read, 0 = write
bit 6   1 = auto-increment address, 0 = single access
bit 5:0 register address (0x00-0x3F)
```

During the command byte, MISO is ignored. For a read, the ASIC drives data
starting with the next byte. For a write, the host sends data bytes after the
command.

Single write:

```
CS low
MOSI: command (write, addr)
MOSI: data byte
CS high
```

Single read:

```
CS low
MOSI: command (read, addr)
MISO: data byte
CS high
```

Burst write:

```
CS low
MOSI: command (write, auto-increment, start address)
MOSI: data0
MOSI: data1
...
CS high
```

Burst read is the same, with MISO returning consecutive bytes.

## Proposed register map

| Address | Name | Access | Description |
|---:|---|---|---|
| 0x00 | ID0 | R | ASCII or magic byte 0 |
| 0x01 | ID1 | R | ASCII or magic byte 1 |
| 0x02 | VERSION | R | Major/minor |
| 0x03 | STATUS | R | Ready, running, error, FIFO flags |
| 0x04 | CONTROL | W | Reset, start, stop, engine select |
| 0x05 | IRQ_STATUS | R/W | Pending interrupt flags; write 1 to clear |
| 0x06 | IRQ_ENABLE | R/W | Interrupt enables |
| 0x07 | CONFIG | R/W | Clock divider, mode, engine config |
| 0x10 | PROG_ADDR_L | R/W | Program address low byte |
| 0x11 | PROG_ADDR_H | R/W | Program address high byte |
| 0x12 | PROG_DATA | R/W | Program data; auto-increments PROG_ADDR |
| 0x13 | PROG_CTRL | R/W | Program write enable, verify, reset PC |
| 0x20 | TX_DATA | W | Write payload byte to TX FIFO |
| 0x21 | RX_DATA | R | Read payload byte from RX FIFO |
| 0x22 | TX_LEVEL | R | TX FIFO level |
| 0x23 | RX_LEVEL | R | RX FIFO level |
| 0x24 | TX_FLUSH | W | Flush TX FIFO |
| 0x25 | RX_FLUSH | W | Flush RX FIFO |
| 0x30 | ENGINE_STATUS0 | R | Per-engine status |
| 0x31 | ENGINE_STATUS1 | R | Per-engine status |
| 0x32 | DEBUG0 | R | Implementation-defined |
| 0x33 | DEBUG1 | R | Implementation-defined |

The map is a starting point. It should be frozen before RTL.

## Program loading

Proposed sequence:

1. Write `CONTROL.RESET` to halt the engine.
2. Write `PROG_ADDR_L` and `PROG_ADDR_H`.
3. Burst-write `PROG_DATA` with the program bytes.
4. Optionally read back and verify.
5. Write `PROG_CTRL.RESET_PC`.
6. Write `CONTROL.START`.

The program memory width and size are architecture decisions. If instructions
are wider than 8 bits, either use multiple bytes per instruction or define a
16/32-bit access mode.

## Data streaming

- Host writes payload bytes to `TX_DATA`.
- The engine consumes them and drives the emulated protocol pins.
- The engine writes received bytes to the RX FIFO.
- Host reads `RX_DATA` or bursts from it.
- `TX_LEVEL` and `RX_LEVEL` provide flow control.
- The optional IRQ can assert when RX data is available, TX space is available,
  or the engine stops/errors.

The host SPI link is fixed. The emulated protocol side is programmable. This is
allowed by the competition.

## IRQ behavior

Proposed:

- IRQ is active high.
- IRQ is asserted while any enabled status bit is set.
- `IRQ_STATUS` shows the cause.
- Writing 1 to a bit in `IRQ_STATUS` clears it.
- IRQ deasserts when no enabled cause remains.
- The host may poll `STATUS` instead of using IRQ.

## Timing and reset

- `rst_n` resets the ASIC.
- A software reset via `CONTROL.RESET` resets the engine and FIFOs but not the
  host interface.
- CS high resets the SPI byte boundary.
- A partially written command or data byte is discarded on CS high.
- The host should not clock SCK while CS is high.

## Throughput estimate

At 25 MHz, 8 bits per SCK cycle:

- Raw: 3.125 MB/s.
- With command/status overhead: lower, but still above 10BASE-T's 1.25 MB/s and
  USB LS's 0.19 MB/s.
- At 50 MHz: 6.25 MB/s raw.

For 10BASE-T receive, the ASIC can stream bytes to the host as they arrive and
let the host buffer the frame, or the ASIC can buffer the frame and expose it
through the RX FIFO. The second option is simpler for FCS checking.

## RP2350 notes

- Use hardware SPI or PIO.
- Use DMA for bulk program load and packet streaming.
- Use a GPIO for CS and optional IRQ.
- The RP2350 is 3.3 V, matching the TT demo board.
- Provide a Python and/or C host library.
- Provide an assembler that emits the program image and a loader that writes it
  over SPI.

## Pin budget

| Signal | Direction | Pins |
|---|---|---:|
| CS | input to ASIC | 1 |
| SCK | input to ASIC | 1 |
| MOSI | input to ASIC | 1 |
| MISO | output from ASIC | 1 |
| IRQ | output from ASIC | 1 optional |

Total: 4 mandatory, 5 with IRQ. On Tiny Tapeout, these can use dedicated pins or
bidirectional pins configured as inputs/outputs.

## Open decisions

- 8-bit vs 16-bit register/data accesses.
- Address width and program memory layout.
- Whether the host interface is a hard SPI slave or implemented by the
  programmable engine.
- Revisit the default 128-byte TX and RX depths after measuring area and throughput.
- IRQ polarity and clear semantics.
- Whether to include a CRC or length field on the SPI link. Not needed for short
  traces, but useful for long cables.
- Whether to support multiple engines and how the host selects them.
- Whether to add a second CS or a parallel fast path.
- Whether to expose a debug trace/FIFO.
