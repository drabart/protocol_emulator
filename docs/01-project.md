# 01 - Project and Competition

## Goal

Design an open-source, general-purpose protocol emulator ASIC.

The chip should behave like a tiny programmable pin processor. Its instructions
read pins, drive pins, and count cycles. The protocol is implemented by the
program, not by fixed protocol blocks in silicon. After fabrication, someone
should be able to write a new program and have the chip speak a protocol the
designer never planned for.

Initial targets:

- UART
- SPI
- I2C

Stretch goals:

- Low-speed USB
- 10 Mbit Ethernet

Other interesting targets:

- JTAG
- SWD
- PS/2
- CAN

## What the judges care about

- Flexibility: can the chip be reprogrammed for new protocols?
- Demonstrated protocols.
- Novel architecture or approach.
- Quality of verification: formal, constrained-random, gate-level, FPGA tests.
- A clear, readable write-up.
- The toolchain and example programs.

A design with fewer protocols but a strong architecture and verification story
can be competitive. Running protocols concurrently, or supporting both
controller and target roles, is a plus but not required.

## Competition rules and constraints

- Process: IHP 130 nm CMOS5L.
- Area: 8x4 tiles, about 1.0 mm2.
- Pins: 24 digital pins, 8 inputs / 8 outputs / 8 bidirectional, plus clock and
  reset.
- I/O: 3.3 V on the Tiny Tapeout demo board.
- No analog pads. Analog/mixed-signal inside the design is allowed if it passes
  precheck.
- Clock: RP2350-generated; 60 MHz is supported.
- The chip is deselected and powered down; state is lost. Reload the program.
- Flops do not start at zero. Use `rst_n`.
- Open source. Public repository with RTL, tests, passing GDS and precheck.
- Submit the toolchain: assembler or equivalent, example programs, write-up.
- Deadline: 18 January 2027.
- Shuttle: March 2027 CMOS5L, subject to foundry schedule.
- Around four designs are planned to be taped out.

## What "protocol emulator" means

A protocol emulator is not a chip with fixed UART, SPI, and I2C blocks. It is a
small processor or pin engine optimized for:

- reading pins,
- driving pins,
- precise cycle timing,
- branching on pin state,
- shifting and counting.

Examples of similar ideas:

- RP2040 PIO state machines.
- TI PRU cores.
- A small CPU with bit-set/bit-clear and cycle-count instructions.

The architecture can be a CPU, multiple engines, an eFPGA, or something else, as
long as it is reprogrammable after fabrication.

## Proposed architecture

```
RP2350 host
  |
  | fixed SPI link (CS, SCK, MOSI, MISO, optional IRQ)
  v
+---------------------------+
| TT ASIC                   |
|                           |
|  SPI slave + registers    |
|  program memory           |
|  programmable engine      |
|  TX/RX FIFOs              |
|  pin mux / bidirectional  |
|                           |
+---------------------------+
  |
  | programmable protocol pins
  v
external device, PHY, transceiver, or cable front end
```

Important split:

- The **host SPI link is fixed**. It loads programs and moves payload data.
- The **emulated protocol side is programmable**. The program defines pin
  directions, timing, framing, and state machines.

This split is allowed. The competition requires the emulated protocol to be
programmable, not the programmer interface.

## Protocol logic boundary

The core protocol logic must run on the TT chip.

| Layer | Where it belongs |
|---|---|
| Analog driver/receiver, transformers, termination | External PHY/transceiver or board analog |
| Line coding (Manchester, MLT-3, NRZI), clock recovery | External PHY if used; or TT chip + external analog for more credit |
| Ethernet MAC: preamble/SFD, addresses, padding, FCS, interframe gap | TT chip |
| USB SIE: NRZI, bit stuffing, CRC5/16, tokens, ACK/NAK/STALL, enumeration | TT chip |
| Program loading, payload, higher-level demo stack (LWIP/TinyUSB, DHCP/HTTP, HID class) | RP2350 host, optional |
| The other endpoint's stack | PC/switch/device; not yours |

Consequences:

- An external Ethernet PHY is fine: it does analog/line/autonegotiation/link; the
  TT chip does the MAC.
- An external device with an integrated MAC (W5500/ENC28J60-style) would put the
  protocol outside the TT chip and defeat the emulator demonstration.
- Low-speed USB can be direct on two 3.3 V pins; the TT chip must do the USB
  SIE/packets/enumeration. A USB-UART bridge is not a protocol emulator.
- The RP2350 may run LWIP/TinyUSB for a higher-level demo, but it must not
  implement the link-layer protocol the ASIC claims to emulate.

See [10-architecture.md](10-architecture.md) and
[11-reference-implementations.md](11-reference-implementations.md).

## Architecture options

The chip can be built as a general CPU, one or more PIO-like engines, a
microcoded FSMD, or a hybrid. Hardwired per-protocol blocks are not acceptable
as the main emulator core because they are not reprogrammable.

The budget is about 32K logic cells (~1 mm2), not 32K NAND gates. A full RP2350
PIO subsystem (3 blocks, 12 SMs) is too big. One or two simplified PIO-like
engines, or a microcoded FSMD, is realistic.

See [10-architecture.md](10-architecture.md) for the comparison, gate estimates,
throughput check, and instruction-set approach.

## Scope

In scope:

- A small programmable engine and its instruction set.
- A host loader and data interface.
- Example programs for UART, SPI, I2C, and selected stretch protocols.
- Verification infrastructure.
- An FPGA prototype and test hardware.
- An ASIC hardened through Tiny Tapeout.

Out of scope:

- A full TCP/IP stack.
- A USB class driver suite.
- A production-grade Ethernet PHY.
- Every optional feature of every protocol.
- A general-purpose high-performance CPU.
- Analog pads on the ASIC.

## Success criteria

Minimum:

- RTL hardens cleanly through the Tiny Tapeout IHP flow.
- At least UART, SPI, and I2C work in simulation and on the FPGA.
- A program can be loaded over SPI and run.
- Gate-level tests pass.
- Repository is documented and open source.

Strong:

- Low-speed USB or 10BASE-T demonstrated.
- Multiple protocols run from the same silicon.
- Formal properties for the core state machines.
- FPGA-in-the-loop tests with real devices.
- Clear write-up explaining architecture, ISA, verification, and limitations.

## Key risks

- Architecture too complex for 1.0 mm2 or the schedule.
- Program memory too small for useful protocols.
- Host SPI interface consumes too many pins.
- Ethernet PHY link speed not forced to 10M.
- USB low-speed analog behavior not robust on a Pmod.
- Trying to support too many protocols instead of doing a few well.
- Underestimating verification and gate-level debug time.
- ASIC reset and clock-domain issues that do not appear on FPGA.