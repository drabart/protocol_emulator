# Protocol Emulator ASIC

A programmable, open-source protocol emulator for the Jane Street / Tiny Tapeout
competition.

The chip is not a fixed UART/SPI/I2C/Ethernet block. It is a small programmable
pin engine: a program reads pins, drives pins, and counts cycles. The protocol
lives in the program, so the same silicon can speak protocols that did not exist
when the chip was fabricated.

This repository is currently documentation-first. The RTL, host protocol, and
protocol programs are still being designed.

## Competition facts

| Item | Value |
|---|---|
| Competition | Jane Street Protocol Emulator ASIC Competition |
| Fabrication | Tiny Tapeout, IHP 130 nm CMOS5L |
| Area | 8x4 tiles, about 1.0 mm2 |
| Digital pins | 24: 8 inputs, 8 outputs, 8 bidirectional |
| Other pins | clock, reset |
| I/O voltage | 3.3 V on the Tiny Tapeout demo board |
| Clock | RP2350-generated, 60 MHz is supported |
| Analog pads | None; analog/mixed-signal inside the design is allowed if it passes precheck |
| Deadline | 18 January 2027 |
| Shuttle | March 2027 CMOS5L, subject to foundry schedule |
| Winners | Around four designs taped out |
| Requirements | Open source, reprogrammable after fabrication, toolchain and examples included |

The chip is powered down when deselected and loses its state. The program must be
reloaded after the design is selected again. ASIC flops do not start at zero;
use `rst_n`.

## Design direction (proposed)

These are current design choices, not competition requirements.

- Fixed host interface: 4-wire SPI slave between the RP2350 and the ASIC.
- Optional host interrupt/ready output.
- Programmable engine: CPU, PIO-like state machines, or a hybrid.
- Protocol pins are generic digital I/O defined by the program.
- External PHY/transceiver allowed on a Pmod:
  - Ethernet PHY for MII/RGMII.
  - CAN transceiver.
  - USB transceiver/PHY only if needed; low-speed USB can be bit-banged directly.
- The MCU provides programs and payload data. The MCU does not implement the
  emulated protocol.

## What this chip can and cannot be

Can be:

- A UART, SPI, I2C, PS/2, JTAG, SWD, CAN, low-speed USB, or 10BASE-T MAC
  protocol engine implemented in its program.
- A controller, a target/device, a bridge, or a sniffer, depending on the program.
- A 10BASE-T MAC talking to an external PHY over MII or RGMII.

Cannot be:

- An Ethernet PHY. It has no differential line drivers, transformer isolation,
  termination, or analog cable interface.
- A USB high-speed PHY. High-speed USB needs a dedicated PHY.
- A 1 Gbit Ethernet PHY or MAC at full rate on this pin budget and clock.
- A replacement for a real PHY on the cable.

## Quick protocol summary

| Protocol | Core rate | Pins (ASIC side) | Buffer whole message? | Difficulty |
|---|---|---:|---|---|
| UART | User baud, often 115200 | 1 in, 1 out | No | 1/10 |
| SPI | User clock | 3 in, 1 out as target; reverse as controller | No | 2/10 |
| PS/2 | 10-16.7 kHz clock | 2 inout | No | 3/10 |
| I2C | 100/400 kHz, up to 3.4 MHz | 2 inout | No | 4/10 |
| JTAG | User TCK | 3 in, 1 out as target | No | 5/10 |
| SWD | User SWCLK | 1 in, 1 inout as target | No | 6/10 |
| CAN | 125 kbit/s to 1 Mbit/s | 1 out, 1 in to transceiver | Frame: 8 B classic, 64 B FD | 7/10 |
| 10BASE-T via PHY | 10 Mbit/s | MII: 7 in, 5 out; RGMII: 6 in, 6 out | Frame: about 1.5 kB RX | 8/10 |
| Low-speed USB | 1.5 Mbit/s | 2 inout | Packet: up to 8 B | 9/10 |

The ranking is for a minimal working implementation. It assumes external
PHY/transceiver where needed. Exact pin counts, optional pins, and testability are
in [docs/02-protocols.md](docs/02-protocols.md).

## Repository map

```
protocol_emulator/
  README.md                 This file: orientation and quick facts
  CLAUDE.md                 Context and working instructions for Claude
  docs/
    01-project.md           Competition, goal, architecture, scope
    02-protocols.md         Protocol facts, core tasks, pins, buffering
    03-hardware-testing.md  What can be tested on the available FPGA boards
    04-host-spi.md          Draft RP2350-to-ASIC SPI protocol
    05-toolchain.md         RTL, simulation, FPGA, ASIC, verification tools
    06-pin-budget.md        Pin counts and example allocations
    07-open-questions.md    Decisions still to make
    08-references.md        Useful links and local documentation paths
    09-glossary.md          Terms and abbreviations
  src/                      RTL goes here
  test/                     Testbenches and cocotb tests go here
  hardware/                 Pmods and test hardware notes
  tools/                    Assembler, host scripts, utilities
```

## Read in this order

1. [docs/01-project.md](docs/01-project.md) - what the competition asks for.
2. [docs/02-protocols.md](docs/02-protocols.md) - protocol facts and effort.
3. [docs/03-hardware-testing.md](docs/03-hardware-testing.md) - what can be tested now.
4. [docs/04-host-spi.md](docs/04-host-spi.md) - proposed MCU interface.
5. [docs/05-toolchain.md](docs/05-toolchain.md) - software and ASIC flow.
6. [docs/06-pin-budget.md](docs/06-pin-budget.md) - pin allocation.
7. [docs/07-open-questions.md](docs/07-open-questions.md) - what is still undecided.
8. [docs/09-glossary.md](docs/09-glossary.md) - terms and abbreviations.

## Important traps

- At 10 Mbit, both MII and RGMII use a 2.5 MHz clock. RGMII is DDR, but at
  10/100 the second edge repeats the same nibble or is ignored. At 1 Gbit the
  second edge carries the upper nibble.
- If the Ethernet PHY autonegotiates to 100M or 1G, the MII/RGMII clock changes.
  A 10M-only MAC must force the PHY to 10M over MDIO, or use a 10M-only peer.
- USB low/full speed is 3.3 V differential. It does not use negative voltages.
  RS-232 does.
- Low-speed USB needs a 1.5 kOhm pull-up on D- to 3.3 V. The host provides the
  15 kOhm pull-downs.
- The PYNQ-Z2 Ethernet and USB PHYs are wired to the PS, not the PL. A PL
  protocol emulator needs external hardware or the PS path.
- The RK-ZYNQ7100-F has a PL Ethernet PHY (RTL8211F-CG) on RGMII, so it can test
  a PL 10BASE-T MAC directly.
- PYNQ-Z2 Pmod pins are 3.3 V only and have 200 Ohm series resistors. Do not feed
  5 V into them.
- The Tiny Tapeout chip is not 5 V tolerant. Level-shift 5 V protocols such as
  PS/2 or use 3.3 V-compatible transceivers.
- Do not use Vivado IP or Xilinx primitives in the ASIC. Vivado is only for
  FPGA prototyping.
- Flops do not initialize to zero in an ASIC. Use `rst_n`.
- The TT chip is powered down when deselected. Plan for program reload.

## Current status

It would be nice to first think of what instructions we need for each protocol
and I think going larger at first and only shrinking it might also be viable

- [x] Competition and Tiny Tapeout constraints documented.
- [x] Protocol catalog and difficulty ranking.
- [x] Board/testability survey.
- [x] Draft SPI host protocol.
- [x] Toolchain survey.
- [x] Pin budget.
- [ ] Choose architecture (CPU, PIO, hybrid).
- [ ] Define instruction set and program memory.
- [ ] Finalize SPI register map and host toolchain.
- [ ] Implement and verify first protocol (UART, SPI, or I2C).
- [ ] Build FPGA test harness.
- [ ] Harden through LibreLane and run gate-level tests.
