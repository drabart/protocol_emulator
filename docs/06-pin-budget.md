# 06 - Pin Budget

The Tiny Tapeout ASIC has:

- 8 dedicated inputs (`ui_in[7:0]`)
- 8 dedicated outputs (`uo_out[7:0]`)
- 8 bidirectional pins (`uio[7:0]`)
- clock and reset

Bidirectional pins can be used as inputs, outputs, or true bidirectional pins.
That flexibility matters because several protocols plus the host SPI link can
exceed 8 dedicated inputs.

## Host SPI link

Recommended 4-wire SPI slave:

| Signal | Direction | Pins |
|---|---|---:|
| CS | input | 1 |
| SCK | input | 1 |
| MOSI | input | 1 |
| MISO | output | 1 |
| IRQ | output, optional | 1 |

Total: 3 inputs, 1 output, plus optional 1 output.

If pins are tight, use 3-wire SPI:

- CS input
- SCK input
- SDIO bidirectional
- Optional IRQ output

That saves one pin.

## Protocol pin counts

| Protocol | Inputs | Outputs | Bidirectional | Notes |
|---|---:|---:|---:|---|
| UART | 1 | 1 | 0 | TX out, RX in; CTS/RTS optional |
| SPI target | 3 | 1 | 0 | SCLK, MOSI, CS in; MISO out |
| SPI controller | 1 | 3 | 0 | MISO in; SCLK, MOSI, CS out |
| I2C | 0 | 0 | 2 | SCL, SDA open-drain |
| PS/2 | 0 | 0 | 2 | CLK, DATA open-drain |
| JTAG target | 3 | 1 | 0 | TCK, TMS, TDI in; TDO out |
| JTAG host | 1 | 3 | 0 | TDO in; TCK, TMS, TDI out |
| SWD target | 1 | 0 | 1 | SWCLK in; SWDIO bidirectional |
| SWD host | 0 | 1 | 1 | SWCLK out; SWDIO bidirectional |
| CAN | 1 | 1 | 0 | RX in, TX out to transceiver |
| USB LS device | 0 | 0 | 2 | D+, D-; optional VBUS sense and pull-up enable |
| 10BASE-T MII | 7 | 5 | 0 | TX_CLK, RXD0-3, RX_DV, RX_CLK in; TXD0-3, TX_EN out |
| 10BASE-T MII + MDIO | 7 | 6 | 1 | Add MDC out, MDIO bidirectional |
| 10BASE-T RGMII | 6 | 6 | 0 | RXD0-3, RX_CTL, RXC in; TXD0-3, TX_CTL, TXC out |
| 10BASE-T RGMII + MDIO | 6 | 7 | 1 | Add MDC out, MDIO bidirectional |

Optional signals not included:

- UART CTS/RTS.
- SPI multi-CS.
- JTAG TRST/SRST.
- SWD SWO/nRESET.
- CAN standby/error.
- USB VBUS sense and pull-up enable.
- Ethernet RX_ER, COL, CRS, PHY reset.

Reference note:

- The Pico RMII examples need about 9 pins for RMII/MDIO: TX0, TX1, TX_EN,
  RX0, RX1, CRS_DV, 50 MHz REF_CLK, MDIO, MDC.
- MII at 10M uses 12 core pins (4-bit data plus clocks/control); with MDIO it
  is 14 pins. MII is slower (2.5 MHz) and easier for TT than RMII (50 MHz).

## Example allocations

### 10BASE-T MII + MDIO + 4-wire SPI + IRQ

This is the tight case.

| Resource | Allocation | Count |
|---|---|---:|
| Dedicated inputs | TX_CLK, RXD0-3, RX_DV, RX_CLK, SPI CS | 8 |
| Dedicated outputs | TXD0-3, TX_EN, MDC, MISO, IRQ | 8 |
| Bidirectional | MDIO, SPI SCK as input, SPI MOSI as input | 3 |

Result: 8 inputs, 8 outputs, 3 bidirectional used (2 as inputs, 1 true
bidirectional). Fits in 8/8/8.

Alternative: drop IRQ, use 3-wire SPI, or drop MDIO if the PHY is strapped to
10M. That frees pins.

### 10BASE-T RGMII + MDIO + 4-wire SPI + IRQ

| Resource | Allocation | Count |
|---|---|---:|
| Dedicated inputs | RXD0-3, RX_CTL, RXC, SPI CS, SPI SCK | 8 |
| Dedicated outputs | TXD0-3, TX_CTL, TXC, MISO, IRQ | 8 |
| Bidirectional | MDIO, SPI MOSI as input | 2 |

Result: 8 dedicated inputs, 8 dedicated outputs, 2 bidirectional pins used (MDIO
and MOSI-as-input). Fits.

### USB LS + 4-wire SPI + IRQ

| Resource | Allocation | Count |
|---|---|---:|
| Inputs | SPI CS, SCK, MOSI, VBUS sense optional | 3-4 |
| Outputs | MISO, IRQ, pull-up enable optional | 2-3 |
| Bidirectional | USB D+, D- | 2 |

Plenty of pins free.

### CAN + 4-wire SPI + IRQ

| Resource | Allocation | Count |
|---|---|---:|
| Inputs | SPI CS, SCK, MOSI, CAN RX | 4 |
| Outputs | MISO, IRQ, CAN TX | 3 |
| Bidirectional | none | 0 |

Plenty of pins free.

### JTAG target + 4-wire SPI + IRQ

| Resource | Allocation | Count |
|---|---|---:|
| Inputs | TCK, TMS, TDI, SPI CS, SCK, MOSI | 6 |
| Outputs | TDO, MISO, IRQ | 3 |
| Bidirectional | none | 0 |

Fits.

### SWD target + 4-wire SPI + IRQ

| Resource | Allocation | Count |
|---|---|---:|
| Inputs | SWCLK, SPI CS, SCK, MOSI | 4 |
| Outputs | MISO, IRQ | 2 |
| Bidirectional | SWDIO | 1 |

Fits.

### I2C or PS/2 + 4-wire SPI + IRQ

| Resource | Allocation | Count |
|---|---|---:|
| Inputs | SPI CS, SCK, MOSI | 3 |
| Outputs | MISO, IRQ | 2 |
| Bidirectional | SCL/SDA or CLK/DATA | 2 |

Fits easily.

### UART + 4-wire SPI + IRQ

| Resource | Allocation | Count |
|---|---|---:|
| Inputs | RX, SPI CS, SCK, MOSI | 4 |
| Outputs | TX, MISO, IRQ | 3 |
| Bidirectional | none | 0 |

Fits easily.

## Pin allocation rules for RTL

- Keep the host SPI pins fixed early. Changing them later churns constraints and
  tests.
- Prefer dedicated inputs for clocks if possible, but Tiny Tapeout pins are
  generic; sampling a clock on a bidirectional input is allowed if timing works.
- Use bidirectional pins for open-drain protocols.
- Use bidirectional pins as extra inputs when dedicated inputs run out.
- Document every pin and its direction in the top-level RTL and in a table.
- Make the pin map a parameter or a single include file so FPGA and ASIC
  wrappers agree.

## Pin-related risks

- 10BASE-T MII + MDIO + full SPI is tight. Plan the allocation before writing
  RTL.
- If the host interface is a hard SPI block, it consumes pins permanently.
- If the host interface is implemented by the programmable engine, it may save
  dedicated hardware but consume engine cycles.
- A second CS or a parallel host bus may not fit with Ethernet.
- External PHY/transceiver pins are not counted here; only ASIC pins are.