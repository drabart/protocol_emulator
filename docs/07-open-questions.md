# 07 - Open Questions and Decisions

This file separates decided facts from things still to choose.

## Architecture

- [ ] CPU, PIO-like engines, or hybrid?
- [ ] How many engines?
- [ ] Instruction width and encoding.
- [ ] Program memory size and width.
- [ ] Instruction memory: inferred flops, inferred SRAM, or IHP SRAM macro?
- [ ] Data memory: registers, small RAM, FIFOs?
- [ ] Branching, pin input, pin output, shift, counter, wait, and interrupt
      instructions.
- [ ] How does a program select pins and directions?
- [ ] How does a program handle multiple protocols concurrently?
- [ ] How does the host debug or single-step a program?

Candidate architecture shapes:

1. Small CPU with a compact ISA and hard SPI host interface.
2. Multiple PIO-like engines with per-engine instruction memory.
3. CPU plus a few PIO engines for timing-critical protocols.
4. An eFPGA or reconfigurable fabric. Likely too large and too complex.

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

- [ ] Use an external PHY over MII or RGMII?
- [ ] Which PHY Pmod? MII PHY is easier for a bit-level engine; RGMII matches the
      RK board's on-board PL PHY.
- [ ] Force 10M over MDIO, or use a 10M-only link partner?
- [ ] Implement only the MAC, or also Manchester line coding?
- [ ] Buffer one receive frame in the ASIC, or stream to the host?
- [ ] Add ARP/IP, or demo with a custom EtherType?
- [ ] Which FPGA board is the primary Ethernet test target?

Facts to preserve:

- MII and RGMII both use 2.5 MHz at 10M.
- RGMII is DDR, but at 10/100 the second edge repeats the same nibble or is
  ignored.
- The PHY must be forced to 10M or the clock changes.
- Direct cable drive needs analog/transformer hardware; not a TT digital pin
  function.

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
- [ ] Pin down the LibreLane version from the TT action.
- [ ] Set up the TT IHP Verilog template.
- [ ] Set up local hardening with Docker.
- [ ] Set up GitHub Actions for tests and GDS.
- [ ] Choose an open-source license.
- [ ] Write the architecture and ISA documentation.
- [ ] Write the verification write-up.
- [ ] Record a demo video if useful.

## Milestones

Suggested:

1. Repository skeleton and documentation.
2. Host SPI slave + registers + FIFOs in RTL.
3. Program memory and loader.
4. Simple engine and UART program.
5. SPI and I2C programs.
6. FPGA prototype with loopback tests.
7. PS/2, JTAG, SWD programs.
8. CAN program and transceiver test.
9. USB LS packet engine.
10. Ethernet MAC with external PHY.
11. Gate-level tests and hardening.
12. Write-up and submission.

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