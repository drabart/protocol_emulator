# 03 - Hardware and Testability

This document records what can be tested on the available FPGA boards, and what
extra hardware is needed.

Assumption: the protocol engine runs in the PL, using board I/O. Testing through
the PS is noted separately.

## Test matrix

| Protocol | Needs a PHY? | PYNQ-Z2 | RK-ZYNQ7100-F | Extra hardware |
|---|---|---|---|---|
| UART | No | Yes | Yes | Loopback or USB-UART Pmod |
| SPI | No | Yes | Yes | Loopback or SPI device/Pmod |
| I2C | No | Yes | Yes | EEPROM/sensor Pmod or second node |
| PS/2 | No | Yes, with level shift | Yes, with level shift | PS/2 keyboard/mouse, 5 V to 3.3 V |
| JTAG | No | Yes | Yes | JTAG adapter or second FPGA |
| SWD | No | Yes | Yes | CMSIS-DAP/Pi Pico and ARM target |
| CAN | Transceiver only | Yes, add transceiver | Yes, add transceiver | 3.3 V CAN transceiver Pmod, second node |
| Low-speed USB | No for LS | Yes, external USB breakout | Yes, external USB breakout | D+/D-, 1.5 k pull-up, series resistors, host |
| 10BASE-T | Yes | Only via PS or external PHY | Yes, PL PHY on RGMII | MDIO access to force 10M |

## PYNQ-Z2

### Board facts

- Zynq-7020.
- Ethernet PHY: Realtek RTL8211E-VL, 10/100/1000.
- Ethernet connection: RGMII to PS GEM0.
  - RGMII on MIO16-27.
  - MDC/MDIO on MIO52/53.
  - MIO bank 501 at 1.8 V.
  - PHY straps enable RGMII TX and RX delays; Linux uses `rgmii-id`.
- USB PHY: TI TUSB1210 ULPI, on PS USB0.
  - ULPI data, DIR/STP/NXT, CLK on MIO28-39.
  - PHY reset on MIO46.
  - The port is wired as host-only; ID is grounded.
- Pmod headers:
  - 3.3 V I/O.
  - 200 Ohm series resistors between FPGA and connector.
  - ESD arrays on the connector side.
  - Not 5 V tolerant.
- There is no PL Ethernet PHY and no PL USB PHY.

### What this means

- A PL protocol emulator cannot directly drive the on-board Ethernet PHY. It is
  wired to the PS GEM0.
- A PL protocol emulator cannot directly use the on-board USB ULPI PHY. It is
  wired to the PS USB0.
- For PL 10BASE-T, add an external MII or RGMII PHY Pmod.
- For PL low-speed USB, use two PL pins, series resistors, a 1.5 k pull-up, and
  a USB connector. Do not try to reuse the PS USB connector.
- For PS/2, level-shift the 5 V open-drain lines. Do not connect 5 V directly to
  Pmod pins.
- The 200 Ohm series resistors limit high-speed edges. They are fine for UART,
  SPI at moderate speed, I2C, PS/2, JTAG, SWD, CAN, and low-speed USB. They are
  not meant for multi-megabit differential signaling.

### Recommended PYNQ-Z2 tests

1. UART loopback on two Pmod pins.
2. SPI loopback or a SPI Pmod.
3. I2C with an EEPROM/sensor Pmod, using external pull-ups.
4. PS/2 with a level shifter and a keyboard.
5. JTAG target with an external adapter.
6. SWD target with a CMSIS-DAP probe.
7. CAN with a 3.3 V transceiver Pmod and a second node.
8. Low-speed USB with a USB breakout and a PC host.
9. 10BASE-T via PS GEM0/Linux, or with an external PHY Pmod.

## RK-ZYNQ7100-F

### Board facts

- XC7Z100-2FFG900, Zynq-7000.
- Two Ethernet interfaces:
  - PS Ethernet: RTL8211F-CG U18, RGMII on PS MIO16-27, MDC/MDIO on MIO52/53,
    1.8 V I/O.
  - PL Ethernet: RTL8211F-CG U19, RGMII on PL bank 10/11, 3.3 V I/O.
- PL Ethernet key pins:
  - TXC: Y22
  - RXC: AF20
  - MDC: AG19
  - MDIO: AH19
  - TXD/RXD/control on banks 10 and 11.
- Both PHYs use 25 MHz crystals.
- Both RJ45 jacks are HR911130A with integrated magnetics and LEDs.
- USB: USB3320 ULPI PHY on PS USB.
- The board documentation is in `/home/drabart/Projects/fpga_vtx/FPGA_docs`.
  - Schematic: `.../2_Hardware Materials/1_hardware/ZYNQ7100-F V1.0 Schematic.pdf`
  - User manual: `.../1_User Manual/RK-ZYNQ7100-F V1.0 Development Board User Manual (English).pdf`
  - PHY datasheet: `.../2_Hardware Materials/2_Chip Datasheets/ETH/`
- The PL Ethernet PHY is the best on-board target for a PL 10BASE-T MAC.
- The PL PHY is RGMII-only; it does not expose MII.
- At 10M, RGMII uses 2.5 MHz DDR. The PHY must be forced to 10M over MDIO, or
  the link partner must be 10M-only.

### Recommended RK-ZYNQ7100-F tests

1. UART/SPI/I2C on the 40-pin or FMC header.
2. PS/2 with level shifting.
3. JTAG/SWD with external adapters.
4. CAN with a transceiver Pmod.
5. Low-speed USB with a USB breakout.
6. 10BASE-T from the PL through U19:
   - Force 10M over MDIO.
   - Use 2.5 MHz RGMII.
   - Send a valid frame and capture it on a PC.
   - Then add receive and FCS checking.

## Test hardware notes

### UART

- Easiest: loop TX to RX in the FPGA.
- Better: USB-UART Pmod or a second FPGA/MCU.
- No PHY.

### SPI

- Easiest: loop MOSI to MISO.
- Better: SPI flash/EEPROM/sensor Pmod.
- No PHY.

### I2C

- Use a known device with external pull-ups.
- PYNQ-Z2 PmodA has 2.2 k pull-ups on some shared pins; check before relying on
  them.
- No PHY.

### PS/2

- PS/2 is 5 V open-drain. Use a level shifter or open-drain buffer.
- Do not connect 5 V to PYNQ-Z2 Pmod pins.
- A USB-to-PS/2 adapter may not behave like a real PS/2 device; use a real
  keyboard/mouse or a microcontroller.

### JTAG

- Implement a soft TAP in the FPGA and scan it with an external JTAG adapter, or
  implement a JTAG host and scan a real device.
- The on-board JTAG chain is for the Zynq; using it to reach a soft TAP is not
  straightforward. Use a Pmod header instead.

### SWD

- Use a CMSIS-DAP probe (for example a Raspberry Pi Pico running a debugger
  firmware) and an ARM target such as an RP2040 or STM32.
- No PHY.

### CAN

- The FPGA implements the CAN controller.
- Add a 3.3 V CAN transceiver such as SN65HVD230.
- MCP2551 is 5 V; level-shift or use a 3.3 V part.
- Use a second CAN node or a USB-CAN adapter.
- No Ethernet-style PHY.

### Low-speed USB

- Use two PL pins as D+ and D-.
- Series resistors around 22-33 Ohm.
- 1.5 kOhm pull-up on D- to 3.3 V for a low-speed device.
- ESD protection.
- Host provides 15 kOhm pull-downs.
- Connect to a PC or a known-good USB host.
- The TT board is 3.3 V, which matches low/full-speed USB signaling.
- Do not use negative voltages; USB is not RS-232.

### 10BASE-T

- Easiest: external MII PHY Pmod and a 10M link.
- On the RK board: PL RGMII PHY U19.
- Force 10M over MDIO, or use a 10M-only peer.
- Verify the MII/RGMII clock is 2.5 MHz before debugging the MAC.
- Use a PC with Wireshark to capture custom EtherType frames.
- A custom EtherType avoids needing ARP/IP for a first demo.
- Add FCS checking on receive before trying higher layers.
- RMII PHY modules such as LAN8720 are cheap and common. They use 2 data bits
  and a 50 MHz reference clock, which is harder for TT than MII at 2.5 MHz.
  The Pico reference projects use RMII; prefer MII for TT unless only an RMII
  PHY is available.
- `sandeepmistry/pico-rmii-ethernet` and `strags/pico-rmiieth` show the
  PIO/CPU/DMA split and why 100M is out of scope. See
  [11-reference-implementations.md](11-reference-implementations.md).

## Limitations

- No on-board PL Ethernet PHY on PYNQ-Z2.
- No on-board PL USB PHY on either board.
- No on-board CAN transceiver found in the RK schematic; verify before relying on
  one.
- PYNQ-Z2 Pmod pins are not 5 V tolerant.
- PYNQ-Z2 Pmod series resistors limit speed.
- The TT ASIC is 3.3 V and has no analog pads.
- The TT ASIC cannot drive an Ethernet cable or a USB high-speed link directly.