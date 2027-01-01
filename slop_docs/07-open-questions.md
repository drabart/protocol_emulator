# 07 - Open Questions and Decisions

This file separates decided facts from things still to choose.

## Architecture

- [ ] CPU, PIO-like engines, microcoded FSMD, or hybrid?
- [ ] How many engines? Target 1-2 simplified SMs; full RP2350 PIO is too big.
- [ ] Instruction width and encoding.
- [ ] Program memory size and width.
- [ ] Instruction memory: inferred flops, inferred SRAM, or IHP SRAM macro?
- [ ] Data memory: registers, small RAM, FIFOs?
- [ ] Branching, pin input, pin output, shift, counter, wait, and interrupt
      instructions.
- [ ] How does a program select pins and directions?
- [ ] How does a program handle multiple protocols concurrently?
- [ ] How does the host debug or single-step a program?
- [ ] Include a hardware CRC unit for 10BASE-T? Software CRC may be too slow.
- [ ] Include a minimal ALU, or only counters/shifts/compare?

Approach suggested for the instruction set:

- First list the operations each target protocol needs.
- Start with a larger instruction set derived from generic primitives.
- Shrink after synthesis/area measurements.
- Keep instructions generic: pin ops, shift in/out, wait, branch, counter, FIFO,
  move, add/sub/compare. Do not add protocol-specific instructions like
  `UART_TX_BYTE` or `I2C_START`.

Area facts:

- Budget is about 32K logic cells (~1 mm2), not 32K NAND gates; leave headroom.
- Full RP2350 PIO (3 blocks, 12 SMs) is too big.
- One simplified 4-SM PIO block is plausible; two is tight.
- One or two simplified SMs, or a microcoded FSMD, is realistic.
- See [10-architecture.md](10-architecture.md).

Candidate architecture shapes:

1. Small CPU with a compact ISA and hard SPI host interface.
2. One or two PIO-like engines with shared or per-engine instruction memory.
3. Microcoded FSMD with shared shifters, counters, timer, and FIFOs.
4. CPU plus one PIO engine for timing-critical protocols.
5. An eFPGA or reconfigurable fabric. Likely too large and too complex.

## Protocol logic ownership

Proposed decision:

- External PHY/transceiver: analog/line layer only.
- TT chip: MAC/SIE, framing, CRC, bit stuffing, tokens, ACK/NAK/STALL,
  enumeration, error handling.
- RP2350: loader, payload data, optional higher-level demo stack (LWIP/TinyUSB).
- Do not let the RP2350 or an external MAC-integrated device implement the
  emulated link layer.
- See [11-reference-implementations.md](11-reference-implementations.md).

## Host SPI

- [ ] 8-bit or 16-bit data accesses.
- [ ] 8-bit or 16-bit register address.
- [ ] Program memory address width.
- [ ] Command byte format and burst semantics.
- [ ] FIFO depths: TX, RX, program load.
- [ ] IRQ polarity and clear behavior.
- [ ] CRC on the SPI link?
- [ ] Hard SPI slave vs emulated SPI in the engine.
- [ ] 3-wire fallback?
- [ ] Multi-engine selection registers.
- [ ] Debug trace FIFO?

Recommended default until changed:

- 4-wire SPI slave.
- Mode 0, MSB first, 8-bit words.
- 25 MHz recommended, 50 MHz target.
- Command byte with R/W, auto-increment, 6-bit address.
- 16-bit program address registers.
- Optional active-high IRQ.
- 16-64 byte TX/RX FIFOs; optional 2 kB Ethernet frame buffer.

## Protocol priority

Recommended order:

1. UART
2. SPI
3. I2C
4. PS/2
5. JTAG
6. SWD
7. CAN
8. Low-speed USB
9. 10BASE-T via external PHY

Rationale:

- UART/SPI/I2C satisfy the competition's starting set and build confidence.
- PS/2, JTAG, SWD are pin-level protocols with no PHY.
- CAN needs only a cheap transceiver.
- USB LS is protocol-heavy but electrically simple.
- Ethernet needs a PHY or careful analog work; do it after the core is stable.

Open:

- [ ] Which protocols must be in the final demo?
- [ ] Which protocols must run concurrently?
- [ ] Controller, target, or both for each?
- [ ] Which examples go in the repository?
- [ ] Which protocols are tested on FPGA vs simulation only?

## Ethernet

- [ ] Use an external PHY over MII, RMII, or RGMII?
- [ ] Which PHY Pmod? MII PHY is easier for a bit-level engine; RGMII matches the
      RK board's on-board PL PHY; RMII is common on LAN8720 modules but uses a
      50 MHz reference clock.
- [ ] Force 10M over MDIO, or use a 10M-only link partner?
- [ ] Implement only the MAC, or also Manchester line coding?
- [ ] Buffer one receive frame in the ASIC, or stream to the host?
- [ ] Add ARP/IP, or demo with a custom EtherType?
- [ ] Which FPGA board is the primary Ethernet test target?

Facts to preserve:

- 10M is the target. 100M RMII on RP2040 needs a 250 MHz overclock; out of scope.
- MII and RGMII both use 2.5 MHz at 10M. RMII uses 2 bits at 50 MHz.
- RGMII is DDR, but at 10/100 the second edge repeats the same nibble or is
  ignored.
- The PHY must be forced to 10M or the clock changes.
- Direct cable drive needs analog/transformer hardware; not a TT digital pin
  function.
- Pico reference implementations split PIO bit timing from CPU/DMA/LWIP MAC
  handling. The PIO programs alone are not a MAC.
- See [11-reference-implementations.md](11-reference-implementations.md).

## USB

- [ ] Direct low-speed bit-bang, or external ULPI/UTMI PHY?
- [ ] Device only, or host too?
- [ ] Emulate a HID device, a custom vendor device, or just packet-level traffic?
- [ ] Which descriptors are needed for enumeration?
- [ ] How to handle VBUS sense and soft connect?
- [ ] Which host is the test partner: PC, RP2350, or both?

Facts to preserve:

- Low/full speed is 3.3 V differential, no negative voltages.
- Low-speed device needs 1.5 kOhm pull-up on D-.
- Host provides 15 kOhm pull-downs.
- Low-speed data packets are up to 8 bytes.
- Enumeration is required for a real host.
- Pico-PIO-USB uses 3 PIO SMs, 32 instructions, 2 GPIO, and a 15 KB TinyUSB
  stack. It validates direct 2-pin LS/FS bit timing, but the TT stack must be
  much smaller.
- See [11-reference-implementations.md](11-reference-implementations.md).

## CAN

- [ ] Classic CAN only, or CAN FD?
- [ ] Which transceiver? SN65HVD230 is 3.3 V and easy.
- [ ] Which bit rate for the demo?
- [ ] Which second node: another FPGA, an MCU, or a USB-CAN adapter?
- [ ] How much error handling is required for the demo?

## FPGA test platform

- [ ] Primary board: PYNQ-Z2 or RK-ZYNQ7100-F?
- [ ] Which Pmods or headers are available?
- [ ] Build a custom Ethernet PHY Pmod?
- [ ] Build a USB LS breakout?
- [ ] Build a CAN transceiver Pmod?
- [ ] Build a PS/2 level shifter?
- [ ] Which JTAG/SWD probes are available?
- [ ] Is a logic analyzer available for bring-up?

## Verification

- [ ] Which blocks get formal properties?
- [ ] Which testbenches are cocotb vs Verilog?
- [ ] How to generate constrained-random traffic?
- [ ] How to verify CRC/FCS implementations?
- [ ] How to run gate-level tests in CI?
- [ ] How to test the host SPI loader end-to-end?
- [ ] How to test multiple engines concurrently?
- [ ] How to measure coverage?

## Toolchain and submission

- [ ] Verilog or Hardcaml?
- [ ] Which simulator is the default: Verilator or Icarus?
- [ ] Pin down the LibreLane version for the IHP flow (currently 3.1.0rc1).
- [x] Set up the TT IHP Verilog template.
- [ ] Set up and verify local hardening with Docker.
- [ ] Do not add GitHub Actions unless explicitly requested.
- [ ] Choose an open-source license.
- [ ] Write the architecture and ISA documentation.
- [ ] Write the verification write-up.
- [ ] Record a demo video if useful.

## Milestones

Suggested:

1. Repository skeleton and documentation.
2. Architecture decision and initial instruction set derived from protocol
   primitives.
3. Host SPI slave + registers + FIFOs in RTL.
4. Program memory and loader.
5. Simple engine and UART program.
6. SPI and I2C programs.
7. FPGA prototype with loopback tests.
8. PS/2, JTAG, SWD programs.
9. CAN program and transceiver test.
10. USB LS packet engine.
11. Ethernet MAC with external PHY.
12. Gate-level tests and hardening.
13. Write-up and submission.

## Risks

- Architecture too ambitious for area or schedule.
- Program memory too small.
- Host SPI consuming too many pins.
- Ethernet PHY link speed not forced to 10M.
- USB LS analog behavior not robust.
- Too many protocols, too little verification.
- ASIC-only reset/clock issues.
- Running out of time before gate-level tests.
- Using Vivado IP or vendor primitives by accident.

## Decision log

Add dated entries here as decisions are made.

| Date | Decision | Reason |
|---|---|---|
| TBD | Documentation-first repository | Keep facts and open questions visible |
| TBD | SPI host interface proposed | Low pin, decent bandwidth, easy on both sides |
| TBD | External PHY for Ethernet proposed | TT chip cannot be a PHY |
| TBD | Direct low-speed USB proposed | No PHY needed at 3.3 V |
| TBD | Verilog first, Hardcaml optional | Lower toolchain risk |
| TBD | Protocol logic on TT chip, not RP2350/PHY | Competition requires programmability on the ASIC |
| TBD | 10M Ethernet target; 100M out of scope | 100M RMII reference needs 250 MHz |
| TBD | MII preferred over RMII for TT | 2.5 MHz bit rate vs 50 MHz reference clock |
| TBD | Instruction set derived from protocol primitives, start larger | Avoid missing primitives; shrink after synthesis |
| TBD | Vivado IP for FPGA test only | Xilinx IP cannot go into the TT/IHP ASIC |
| TBD | tt-support-tools is a git submodule | Local toolchain needs tt_tool.py and tech DEF templates |
| TBD | Clock set to 50 MHz for now | Matches 50 MHz-friendly division; can raise later |
| TBD | Docker only for hardening | Required by the current local flow; no Podman fallback |
| TBD | No GitHub Actions workflows | Add only if explicitly requested |
