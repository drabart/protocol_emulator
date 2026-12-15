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
| Project clock | 50 MHz currently (`info.yaml` 50 MHz, `CLOCK_PERIOD` 20 ns); can be raised later |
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
- Programmable engine: CPU, PIO-like state machines, microcoded FSMD, or a
  hybrid. Instruction set to be derived from protocol primitives, then shrunk.
- Protocol pins are generic digital I/O defined by the program.
- External PHY/transceiver allowed on a Pmod:
  - Ethernet PHY for MII/RGMII.
  - CAN transceiver.
  - USB transceiver/PHY only if needed; low-speed USB can be bit-banged directly.
- The MCU provides programs and payload data. The MCU does not implement the
  emulated protocol.

## Protocol logic boundary

The core protocol logic must be on the TT chip, in its program.

- External PHY/transceiver: analog/line layer only (differential driver,
  transformers, Manchester/MLT-3, autonegotiation, link).
- TT chip: MAC/SIE, framing, CRC, bit stuffing, tokens, ACK/NAK/STALL,
  enumeration, error handling.
- RP2350 host: program loading, payload data, and optional higher-level demo
  stack (LWIP/TinyUSB, DHCP/HTTP, HID class). It must not implement the emulated
  link-layer protocol.
- Other endpoint: PC/switch/device implements its own protocol stack.

See [slop_docs/11-reference-implementations.md](slop_docs/11-reference-implementations.md)
for the boundary in practice.

## Architecture direction (proposed)

The budget is about 32K logic cells, not 32K NAND gates, and less after routing
and clock-tree overhead. A full RP2350 PIO subsystem (3 blocks, 12 SMs) is too
big. A single simplified PIO-like engine or microcoded FSMD is realistic; one or
two SMs plus a fixed SPI host is the current direction.

See [slop_docs/10-architecture.md](slop_docs/10-architecture.md) for the CPU/PIO/FSM
comparison, gate estimates, throughput check, and instruction-set approach.

## Reference implementations reviewed

- `sandeepmistry/pico-rmii-ethernet`: 10 Mbit RMII on RP2040 with tiny PIO TX/RX
  plus CPU/DMA/LWIP. Good 10M model.
- `strags/pico-rmiieth`: 100 Mbit RMII, 250 MHz overclock, 3 PIO SMs, 32-bit DMA.
  Shows why 100M is out of scope for TT.
- `sekigon-gonnoc/Pico-PIO-USB`: USB FS/LS host/device with 3 PIO SMs,
  32 instructions, 2 GPIO, and a 15 KB TinyUSB stack. Good low-speed USB bit
  timing reference; stack must be much smaller for TT.

Details and lessons are in
[slop_docs/11-reference-implementations.md](slop_docs/11-reference-implementations.md).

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
in [slop_docs/02-protocols.md](slop_docs/02-protocols.md).

## Repository map

```
protocol_emulator/
  README.md                 This file: orientation and quick facts
  CLAUDE.md                 Context and working instructions for Claude
  INSTALL.md                From-scratch Arch Linux installation guide
  docs/info.md              Tiny Tapeout project datasheet
  slop_docs/
    01-project.md           Competition, goal, architecture, scope
    02-protocols.md         Protocol facts, core tasks, pins, buffering
    03-hardware-testing.md  What can be tested on the available FPGA boards
    04-host-spi.md          Draft RP2350-to-ASIC SPI protocol
    05-toolchain.md         RTL, simulation, FPGA, ASIC, verification tools
    06-pin-budget.md        Pin counts and example allocations
    07-open-questions.md    Decisions still to make
    08-references.md        Useful links and local documentation paths
    09-glossary.md          Terms and abbreviations
    10-architecture.md      CPU/PIO/FSM options, area budget, throughput
    11-reference-implementations.md  Pico Ethernet/USB projects and lessons
    12-local-toolchain.md   Tiny Tapeout local Verilog flow, tests, hardening
  info.yaml                 Tiny Tapeout project metadata (8x4 tiles)
  tt/                       Tiny Tapeout support-tools (git submodule)
  GLOSSARY.md               Concise IC/Tiny Tapeout terminology for the team
  src/                      RTL goes here (src/project.v, src/config.json)
  test/                     cocotb/Verilog tests go here
  hardware/                 Pmods and test hardware notes
  tools/                    Local environment and helper scripts
```

## Quick start (local toolchain)

```sh
./tools/run-rtl-tests.sh
./tools/run-harden.sh
```

See [slop_docs/12-local-toolchain.md](slop_docs/12-local-toolchain.md) for the local
environment paths, Docker notes, and gate-level test steps.

## Read in this order

1. [slop_docs/01-project.md](slop_docs/01-project.md) - what the competition asks for.
2. [slop_docs/02-protocols.md](slop_docs/02-protocols.md) - protocol facts and effort.
3. [slop_docs/03-hardware-testing.md](slop_docs/03-hardware-testing.md) - what can be tested now.
4. [slop_docs/04-host-spi.md](slop_docs/04-host-spi.md) - proposed MCU interface.
5. [slop_docs/05-toolchain.md](slop_docs/05-toolchain.md) - software and ASIC flow.
6. [slop_docs/06-pin-budget.md](slop_docs/06-pin-budget.md) - pin allocation.
7. [slop_docs/07-open-questions.md](slop_docs/07-open-questions.md) - what is still undecided.
8. [slop_docs/09-glossary.md](slop_docs/09-glossary.md) - terms and abbreviations.
9. [slop_docs/10-architecture.md](slop_docs/10-architecture.md) - CPU/PIO/FSM and area budget.
10. [slop_docs/11-reference-implementations.md](slop_docs/11-reference-implementations.md) - Pico Ethernet/USB references.
11. [slop_docs/12-local-toolchain.md](slop_docs/12-local-toolchain.md) - local Tiny Tapeout flow.
12. [INSTALL.md](INSTALL.md) - install on Arch Linux.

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
- The Pico RMII examples are MAC + PIO + CPU/DMA + LWIP/TinyUSB. The PIO
  programs alone are not the MAC; TT must implement the MAC/protocol logic
  itself.
- 100 Mbit Ethernet is out of scope: the RP2040 example needs a 250 MHz
  overclock. 10 Mbit is the target.
- RMII uses 2 bits at a 50 MHz reference clock; MII at 10M is 4 bits at 2.5 MHz
  and is easier for TT.
- Do not put the emulated link layer in the RP2350 or in an external
  MAC-integrated device. External PHY/transceiver = physical/line only.
- A full RP2350 PIO block is large; plan on 1-2 simplified SMs, not 12.
- Vivado has UART/SPI/I2C/CAN/Ethernet IP, but it is only for FPGA test
  partners/reference and cannot go into the ASIC.

## Current status

Proposed approach: derive the instruction set from the protocol primitives,
start with a larger instruction set, and shrink it after measuring area and
usage.

- [x] Competition and Tiny Tapeout constraints documented.
- [x] Protocol catalog and difficulty ranking.
- [x] Board/testability survey.
- [x] Draft SPI host protocol.
- [x] Toolchain survey.
- [x] Pin budget.
- [x] Architecture options, area budget, and Pico reference survey.
- [x] Tiny Tapeout IHP Verilog template integrated (8x4, base module).
- [x] Local RTL test passing with cocotb/Icarus.
- [x] Full local hardening completed (DRC/LVS/Antenna passed).
- [ ] Gate-level test.
- [ ] Choose architecture (CPU, PIO, FSMD, hybrid).
- [ ] Derive initial instruction set from protocol primitives.
- [ ] Define instruction set and program memory.
- [ ] Finalize SPI register map and host toolchain.
- [ ] Implement and verify first protocol (UART, SPI, or I2C).
- [ ] Build FPGA test harness.
- [ ] Harden through LibreLane and run gate-level tests.
