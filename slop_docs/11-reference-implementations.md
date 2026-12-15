# 11 - Reference Implementations

These open-source RP2040/RP2350 projects were reviewed as architecture
references. They are not TT ASIC designs and their code is not in this
repository. Check their licenses if reusing anything.

| Project | Link | License | What it demonstrates |
|---|---|---|---|
| pico-rmii-ethernet | https://github.com/sandeepmistry/pico-rmii-ethernet | BSD-3-Clause | 10 Mbit Ethernet on RP2040 with RMII PHY, PIO, DMA, LWIP |
| pico-rmiieth | https://github.com/strags/pico-rmiieth | BSD-3-Clause | 100 Mbit Ethernet on overclocked RP2040 with RMII PHY, PIO, DMA |
| Pico-PIO-USB | https://github.com/sekigon-gonnoc/Pico-PIO-USB | MIT | USB FS/LS host/device with PIO and a software stack |

## Common pattern

All three split the problem the same way:

```
PIO state machines        = bit-level, cycle-accurate line timing
CPU + DMA + software      = frames, CRC, bit stuffing, packets, queues, stack
External PHY (Ethernet)   = analog line, Manchester/MLT-3, autoneg, link
External pull-up/resistors= USB low/full-speed electrical setup
```

That split is directly relevant to the TT protocol emulator, but the TT chip
cannot absorb the CPU/DMA/LWIP/TinyUSB resources of a Pico.

## pico-rmii-ethernet (10 Mbit)

Hardware:

- Raspberry Pi Pico (RP2040) plus an RMII PHY module, for example LAN8720.
- Wiring: TX0, TX1, TX_EN, RX0, RX1, CRS_DV/RX_DV, 50 MHz REF_CLK, MDIO, MDC.

How it works:

- RP2040 system clock is driven from the PHY's 50 MHz RMII reference clock.
- PIO clock divider is 10, so the PIO runs at 5 MHz.
- TX PIO program is essentially `out pins, 3`: two data bits plus TX_EN per
  cycle. 2 bits x 5 MHz = 10 Mbit/s.
- RX PIO waits for CRS/DV and data transitions, then `in pins, 2`, auto-pushing
  every 8 bits into the RX FIFO.
- The CPU builds the frame: pads to 60 bytes, computes CRC-32 in C, converts
  each byte to four 2-bit RMII dibits, adds preamble/SFD (31 x 0x05 plus 0x07),
  appends CRC, and appends idle entries.
- DMA streams encoded bytes to/from the PIO FIFOs.
- A GPIO falling-edge interrupt on CRS_DV stops RX at end of frame.
- MDIO/MDC are bit-banged from C; the code advertises 10M only in PHY register
  4 and restarts autoneg in register 0.
- LWIP runs with `NO_SYS`; core 1 polls the Ethernet interface and core 0 runs
  DHCP/HTTP.

Limitations:

- RP2040 is underclocked to 50 MHz.
- Link is set to 10 Mbit; 100 Mbit TX had issues.
- LWIP `NO_SYS`, no socket/netconn API.
- CPU does padding, CRC, packing/unpacking, and protocol stack.

Lessons for TT:

- 10 Mbit Ethernet is feasible with a tiny PIO-like engine and a 5 MHz bit rate.
- The PHY handles the cable/Manchester/autoneg side; the Pico handles the MAC.
- The PIO programs are tiny, but the CPU/DMA/LWIP do a lot. A TT design must put
  the MAC/framing/CRC in its own engine/program or hardware.
- RMII uses a 50 MHz reference clock. MII at 10M is 4 bits at 2.5 MHz and is much
  easier for the TT clock and pin timing. Use MII if adding an external PHY.

## pico-rmiieth (100 Mbit)

Hardware:

- Raspberry Pi Pico plus LAN8720 module; 9 pins for RMII/MDIO; 50 MHz REF_CLK
  input.

How it works:

- Overclocks the Pico to **250 MHz** to meet 100 Mbit RMII timing.
- Uses **3 PIO state machines** on one PIO:
  - clock edge/IRQ generator (`eth_clk`),
  - RX shifter (`eth_rx`),
  - TX shifter with side-set TX_EN (`eth_tx`).
- Uses 32-bit DMA and packet queues (default queue buffers 8192 bytes each).
- CPU builds packets including the 8-byte preamble/SFD and computes FCS with a
  lookup table.
- Supports 100 Mbit; LAN8720 does the PHY side.

Lessons for TT:

- 100 Mbit RMII needs 250 MHz on RP2040; TT is limited to about 60 MHz.
- 100 Mbit Ethernet is not a realistic TT target.
- It confirms that at high speed the CPU/DMA/queueing dominate, not just the
  PIO program.
- Use it as evidence that 10 Mbit is the right Ethernet stretch goal.

## Pico-PIO-USB

README resource usage:

- 1 PIO, 3 state machines, 32 instructions.
- 2 GPIO for D+/D-.
- 15 KB ROM/RAM for the software stack (TinyUSB).
- Supports FS host, LS host, hub, multi-port, FS device.
- External 1.5 kOhm pull-up on D+ is needed for a full-speed device example.

How it works:

- TX path:
  - The CPU pre-encodes data and bit stuffing into PIO program addresses.
  - PIO uses `out pc, 2` to jump to tiny instruction slots that drive D+/D- as
    J/K/SE0.
- RX path:
  - One SM detects edges and EOP.
  - One SM decodes NRZI and pushes bits into the RX FIFO.
- The CPU does bit stuffing/unstuffing, CRC5/CRC16, PID/token/data/handshake
  handling, enumeration, and TinyUSB.

Lessons for TT:

- Low-speed USB (1.5 Mbit/s) can be done with two 3.3 V pins and a small
  PIO-like engine. No USB PHY is required for LS.
- The electrical side is simple: series resistors and the correct 1.5 kOhm
  pull-up.
- The protocol/software side is the hard part: tokens, handshakes, CRC, and
  enumeration.
- The 3 SMs and 15 KB TinyUSB stack cannot simply be copied into 32K logic cells.
  For TT, implement a simplified low-speed device engine and keep descriptors and
  higher-level class behavior minimal.
- Pico-PIO-USB is a good model for the bit-level TX/RX/NRZI split, not for the
  full stack.

## Where the protocol logic should live

For the competition, the core protocol logic must be on the TT chip, in its
program.

| Layer | Where it belongs |
|---|---|
| Analog differential driver/receiver, transformers, termination | External PHY/transceiver or board analog |
| Line coding (Manchester, MLT-3, NRZI), clock recovery | External PHY if using one; or TT chip + external analog if targeting more credit |
| Ethernet MAC: preamble/SFD, addresses, padding, FCS, interframe gap | TT chip |
| USB SIE: NRZI, bit stuffing, CRC5/16, tokens, ACK/NAK/STALL, enumeration | TT chip |
| Program loading, payload data, higher-level demo stack (LWIP/TinyUSB, DHCP/HTTP, HID class) | RP2350 host, optional |
| The other endpoint's protocol stack | PC/switch/device; not yours |

Examples:

- Ethernet with an external PHY: the PHY does analog/Manchester/autoneg/link;
  the TT chip does the MAC. This is allowed and expected. A W5500/ENC28J60-style
  device with an integrated MAC would put the protocol on the external device
  and would not demonstrate the emulator.
- USB low-speed direct: the TT chip does D+/D- timing, NRZI, bit stuffing, CRC,
  packets, handshakes, and enumeration. An external USB-UART bridge would do the
  protocol for you; not acceptable.
- RP2350 host: loads programs, supplies payload bytes, and may run the
  higher-level application. It must not implement the emulated link layer.

The competition FAQ says it directly: for USB and Ethernet, the more of the
line coding, CRC, and clock recovery the chip does itself, the better. External
PHYs/transceivers are allowed, but the protocol work should be in the chip's
program.

## What not to copy blindly

- Do not copy the 250 MHz overclock or 100 Mbit RMII path into the TT design.
- Do not assume the PIO programs alone are the MAC; the CPU/DMA do framing/CRC.
- Do not copy 15 KB TinyUSB or a full LWIP stack into the TT program memory.
- Do not move the emulated protocol into the RP2350 host or an external
  MAC-integrated device.
- Do not use RMII 50 MHz when MII 2.5 MHz is easier for TT, unless the chosen PHY
  only supports RMII.
- Do not feed 5 V into 3.3 V Pmod pins; USB LS/FS data is 3.3 V.

## Summary

- 10 Mbit Ethernet: use `sandeepmistry/pico-rmii-ethernet` as the model for
  PIO + MAC split; TT should prefer MII at 2.5 MHz.
- 100 Mbit Ethernet: use `strags/pico-rmiieth` to see why it is out of scope.
- Low-speed USB: use `Pico-PIO-USB` as the model for NRZI/line timing; implement
  a much smaller protocol stack in the TT chip.
- External PHY/transceiver: physical/line layer only. Protocol logic on the TT
  chip.