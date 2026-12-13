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