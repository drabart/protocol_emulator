# CLAUDE.md

Working notes for Claude or another coding agent on this repository.

## What this project is

An open-source, programmable protocol emulator ASIC for the Jane Street / Tiny
Tapeout competition. The chip is a small pin-timing engine. Programs read pins,
drive pins, and count cycles. The protocol is software, not fixed silicon.

The intended external host is the RP2350 on the Tiny Tapeout demo board, using a
fixed SPI link. The emulated protocol side is programmable and can be UART, SPI,
I2C, PS/2, JTAG, SWD, CAN, low-speed USB, or 10BASE-T with an external PHY.

## Hard constraints

- Process: IHP 130 nm CMOS5L through Tiny Tapeout.
- Area: 8x4 tiles, about 1.0 mm2.
- Pins: 8 inputs, 8 outputs, 8 bidirectional, plus clock and reset.
- I/O: 3.3 V on the demo board.
- Clock: RP2350-generated; 60 MHz is supported.
- No analog pads. Analog/mixed-signal inside the design is allowed if it passes
  precheck.
- The chip is deselected/powered down and loses state. The program must reload.
- Flops do not start at zero. Use `rst_n`.
- Open source. No proprietary or encrypted IP.
- The design must be reprogrammable after fabrication.
- Toolchain and example programs are part of the deliverable.

## Current direction

- Fixed 4-wire SPI slave host interface:
  - CS, SCK, MOSI, MISO.
  - Optional IRQ/ready output.
  - 8-bit words, mode 0, MSB first, CS active low.
  - Register/FIFO style protocol, see docs/04-host-spi.md.
- Programmable engine:
  - Architecture not chosen yet. Candidates: small CPU, PIO-like engines, or a
    hybrid with a hard SPI host block and programmable protocol engines.
- External hardware allowed on Pmods:
  - Ethernet PHY for MII or RGMII.
  - CAN transceiver.
  - USB transceiver/PHY if used; low-speed USB can be direct.
- The MCU loads programs and supplies payload data. It must not implement the
  emulated protocol.

## Read these first

1. README.md - orientation and quick facts.
2. docs/01-project.md - competition and scope.
3. docs/02-protocols.md - protocol details, pins, buffering.
4. docs/03-hardware-testing.md - board-specific testability.
5. docs/04-host-spi.md - current host protocol draft.
6. docs/05-toolchain.md - software and ASIC flow.
7. docs/06-pin-budget.md - pin allocation.
8. docs/07-open-questions.md - unresolved decisions.
9. docs/09-glossary.md - terms and abbreviations.

## File map

- `docs/` - human-readable design notes. Keep facts separated from proposals.
- `src/` - RTL. Currently no RTL.
- `test/` - testbenches and cocotb tests. Currently no tests.
- `hardware/` - Pmod and test-hardware notes. Currently no hardware files.
- `tools/` - assembler, host scripts, utilities. Currently no tools.

## Coding conventions

- Prefer Verilog-2001 or a conservative SystemVerilog subset that Yosys and
  LibreLane support.
- Use synchronous design with `clk` and active-low `rst_n`.
- No latches. No uninitialized state assumptions.
- No Xilinx primitives, Vivado IP, or vendor-specific cells in the ASIC core.
- Keep portable RTL separate from FPGA and ASIC wrappers.
- Use parameters for widths and depths.
- Keep the host interface fixed and documented; keep the emulated side
  programmable.
- Do not hard-wire a single emulated protocol into the silicon.
- Write tests with cocotb and pytest where practical.
- Use formal (SymbiYosys) for state machines and handshakes.
- Run Verilator lint and gate-level tests before submission.

## Toolchain

Development and simulation:

- OSS CAD Suite: Verilator, Icarus Verilog, Yosys, SymbiYosys, GTKWave.
- cocotb + pytest.
- Verible for lint/format if available.

FPGA prototyping:

- Vivado and Vitis for PYNQ-Z2 and RK-ZYNQ7100-F.
- Vivado IP is allowed only as a test partner/reference, never in the ASIC.

ASIC:

- Tiny Tapeout IHP Verilog template.
- `tt-support-tools`.
- LibreLane, OpenROAD, Yosys, KLayout/Magic.
- PDK: `ihp-sg13cmos5l`.
- Docker is required for local hardening.
- GitHub Actions `tt-gds-action` for GDS and gate-level tests.

Typical local hardening commands:

```sh
export PDK_ROOT=~/ttsetup/pdk
export PDK=ihp-sg13cmos5l
export LIBRELANE_TAG=3.1.0.dev8   # use the version from tt-gds-action

./tt/tt_tool.py --pdk $PDK --create-user-config
./tt/tt_tool.py --pdk $PDK --harden
./tt/tt_tool.py --pdk $PDK --print-warnings
```

Gate-level tests:

```sh
cd test
make -B GATES=yes
```

## Protocol facts to preserve

- UART: start/stop bits, baud, 8N1 baseline. No ACK or negotiation.
- SPI: CS/SCLK/MOSI/MISO, modes 0-3, no ACK. CS frames a transaction.
- I2C: open-drain SCL/SDA, START/STOP, 7-bit address, ACK/NACK, repeated start.
  Clock stretching and arbitration are optional but relevant.
- PS/2: open-drain clock/data, 11-bit frame, parity, ACK. Usually 5 V; level
  shift for 3.3 V FPGAs.
- JTAG: TCK/TMS/TDI/TDO, TAP state machine, IR/DR scan, IDCODE/BYPASS.
- SWD: SWCLK/SWDIO, line reset, request/ACK, turnaround, parity, DP/AP.
- CAN: TX/RX to a transceiver, bit stuffing, CRC15, ACK slot, arbitration,
  error frames. Classic frame is 8 bytes; CAN FD is 64 bytes.
- USB low-speed: 1.5 Mbit/s, 3.3 V differential D+/D-, NRZI, bit stuffing,
  CRC5/16, tokens, ACK/NAK/STALL, enumeration. 1.5 kOhm pull-up on D-.
  Data packets are up to 8 bytes. No negative voltages.
- 10BASE-T: 10 Mbit/s Manchester on two pairs. MII is 4 bits at 2.5 MHz.
  RGMII is 4-bit DDR at 2.5 MHz; at 10/100 the second edge repeats the same
  nibble or is ignored. Frame: preamble, SFD, MACs, type/length, payload, FCS.
  FCS is CRC-32 over destination MAC through payload. Ethernet MAC has no ACK.
- Autonegotiation and link pulses are PHY functions. If using an external PHY,
  the ASIC does the MAC. The PHY must be forced to 10M or the MII/RGMII clock
  changes.

## Buffering facts

- UART, SPI, I2C, PS/2: byte-level FIFO is enough. No full message buffer.
- JTAG/SWD: one scan/packet or register is enough.
- CAN: buffer the frame; 8 bytes classic, 64 bytes FD.
- USB LS: buffer per packet, up to 8 bytes; descriptors for enumeration.
- 10BASE-T: buffer one receive frame, about 1.5 kB, for FCS. Transmit can stream
  if the length is known.

## Board facts

PYNQ-Z2:

- Zynq-7020.
- Ethernet: RTL8211E-VL, RGMII to PS GEM0 on MIO16-27, MDIO on MIO52/53.
  Not accessible from PL.
- USB: TUSB1210 ULPI PHY on PS USB0. Not accessible from PL.
- Pmod pins: 3.3 V, 200 Ohm series, not 5 V tolerant.
- PL protocol emulator testing:
  - UART/SPI/I2C/PS2/JTAG/SWD/CAN/USB LS with external adapters.
  - 10BASE-T only through PS GEM or an external PHY Pmod.

RK-ZYNQ7100-F:

- XC7Z100-2FFG900.
- PS Ethernet: RTL8211F-CG, RGMII on MIO16-27, MDC/MDIO on MIO52/53, 1.8 V I/O.
- PL Ethernet: RTL8211F-CG U19, RGMII on PL bank 10/11, 3.3 V I/O,
  MDC AG19, MDIO AH19. Best board for a PL 10BASE-T MAC.
- USB: USB3320 ULPI PHY on PS USB.
- Both Ethernet jacks are HR911130A with integrated magnetics and LEDs.

## Do not

- Do not use Vivado IP, Xilinx primitives, or encrypted netlists in the ASIC.
- Do not implement a USB PHY or Ethernet PHY on the TT chip; no analog pads.
- Do not use negative voltages for USB.
- Do not feed 5 V into PYNQ-Z2 Pmod pins.
- Do not assume a PHY will stay at 10M without forcing it.
- Do not let the MCU implement the emulated protocol for the ASIC.
- Do not hard-wire one emulated protocol into the silicon.
- Do not assume ASIC flops reset to zero.
- Do not rely on the chip retaining state after deselection.
- Do not claim MII and RGMII transfer the same amount of data at 10M; RGMII is
  DDR but the extra edge does not carry a second nibble at 10/100.

## Open tasks

- Choose architecture: CPU, PIO, or hybrid.
- Define instruction set, program memory size, and SRAM strategy.
- Finalize SPI register map, addressing, burst mode, IRQ behavior.
- Choose first protocol and write cocotb tests.
- Build FPGA test harness for the chosen board.
- Design Ethernet PHY Pmod or use an existing MII PHY Pmod.
- Decide whether to implement 10BASE-T line coding in the ASIC or use a PHY.
- Decide USB LS direct bit-bang vs external ULPI/UTMI PHY.
- Choose CAN transceiver and test node.
- Set up TT template, precheck, LibreLane hardening, and CI.
- Pick an open-source license.

When changing this file, keep facts and proposals clearly separated.