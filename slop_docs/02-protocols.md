# 02 - Protocol Catalog

This document collects facts about the protocols discussed for the emulator. It
separates wire-protocol facts from implementation suggestions.

## Summary table

| Protocol | Rate | ASIC-side pins | Buffer whole message? | Core handshake | Difficulty |
|---|---|---:|---|---|---|
| UART | User baud | 1 in, 1 out | No | None | 1/10 |
| SPI | User clock | 3 in, 1 out as target | No | None | 2/10 |
| PS/2 | 10-16.7 kHz | 2 inout | No | ACK bit | 3/10 |
| I2C | 100/400 kHz, up to 3.4 MHz | 2 inout | No | ACK/NACK | 4/10 |
| JTAG | User TCK | 3 in, 1 out as target | No | None | 5/10 |
| SWD | User SWCLK | 1 in, 1 inout as target | No | ACK/WAIT/FAULT | 6/10 |
| CAN | 125 kbit/s to 1 Mbit/s | 1 out, 1 in to transceiver | Frame: 8 B classic, 64 B FD | ACK slot | 7/10 |
| 10BASE-T via PHY | 10 Mbit/s | MII: 7 in, 5 out; RGMII: 6 in, 6 out | Frame: about 1.5 kB RX | No MAC ACK | 8/10 |
| Low-speed USB | 1.5 Mbit/s | 2 inout | Packet: up to 8 B | ACK/NAK/STALL, enumeration | 9/10 |
| 10BASE-T direct | 10 Mbit/s | 1 in, 1 out plus analog | Frame | No MAC ACK | 10/10 |

Pin counts are for a minimal single role. Optional signals are listed in each
section. Counts are ASIC pins, not connector or bus pins.

## UART

Facts:

- Asynchronous serial.
- Idle high.
- Frame: start bit (0), 5-9 data bits, optional parity, 1-2 stop bits.
- Common setting: 8 data bits, no parity, 1 stop bit (8N1).
- Data is usually LSB first.
- No clock line; both sides must agree on baud rate within a few percent.
- No ACK, no addressing, no negotiation.
- Optional hardware flow control: RTS/CTS.
- Optional software flow control: XON/XOFF.

Core to implement:

- Baud-rate timing or oversampling.
- Start-bit detection.
- Data-bit sampling.
- Stop-bit generation/checking.
- Optional parity.
- Optional flow control.

Pins:

- TX output.
- RX input.
- Optional CTS input, RTS output.
- No bidirectional pins needed unless using a single-wire variant.

Buffer:

- One byte is enough at each end.
- A small FIFO is convenient.
- No message boundary exists at the UART level.

Difficulty: 1/10. Timing is simple, no handshake, and errors are easy to debug.

## SPI

Facts:

- Synchronous serial.
- Four wires: CS (chip select), SCLK, MOSI, MISO.
- CS is also called SS (slave select) or nCS/CS# when active low.
- CS frames a transaction; it is not a byte delimiter.
- Clock polarity (CPOL) and clock phase (CPHA) define modes 0-3.
- Common mode: 0 (CPOL=0, CPHA=0), data sampled on the first clock edge.
- MSB first is common; LSB first is possible.
- Full duplex: MOSI and MISO shift simultaneously.
- No ACK and no addressing at the SPI level.
- Multi-slave uses one CS per slave, or daisy-chaining.
- 3-wire SPI shares one bidirectional data line; dual/quad SPI use more data
  lines.

Core to implement:

- CS detection.
- SCLK edge detection and mode handling.
- Shift register for TX and RX.
- Bit counter and transaction framing.
- Optional multi-CS or daisy-chain support.

Pins:

- SPI target: SCLK input, MOSI input, CS input, MISO output.
- SPI controller: SCLK output, MOSI output, CS output, MISO input.
- 3-wire: SCLK, CS, one bidirectional data pin.

Buffer:

- One byte or word shift register is enough.
- A FIFO is useful for streaming.
- The protocol itself does not define a message length; the device or a higher
  layer does.

Difficulty: 2/10. Logically simple, but mode handling and high-speed timing can
add work.

## PS/2

Facts:

- Two open-drain lines: clock and data.
- Usually 5 V; level shifting is needed for 3.3 V FPGAs.
- Host controls the clock.
- Frame: start bit (0), 8 data bits LSB first, odd parity, stop bit (1).
- The device sends an ACK bit for host-to-device bytes.
- Device-to-host transmission is also possible.
- Clock typically 10-16.7 kHz.
- Host can inhibit the bus by holding clock low.
- No addressing and no negotiation.

Core to implement:

- Open-drain drive and release.
- Clock generation or clock sampling.
- Start/stop detection.
- Parity generation/checking.
- ACK bit handling.
- Host-to-device and device-to-host directions if both are supported.

Pins:

- 2 bidirectional open-drain pins: CLK and DATA.
- Optional pull-ups are external.

Buffer:

- One byte/frame is enough.
- No full-message buffer.

Difficulty: 3/10. Simple frame, but bidirectional open-drain behavior and 5 V
level shifting add care.

## I2C

Facts:

- Two open-drain lines: SCL and SDA.
- External pull-ups are required.
- START and STOP conditions frame a transaction.
- 7-bit addressing plus a read/write bit; 10-bit addressing is optional.
- Every byte is followed by an ACK (low) or NACK (high) bit.
- Repeated START is used for combined transactions.
- Clock stretching lets a target hold SCL low.
- Multi-master arbitration is optional.
- Common rates: 100 kHz, 400 kHz, 1 MHz, 3.4 MHz.
- No negotiation.

Core to implement:

- START/STOP detection and generation.
- Address matching.
- ACK/NACK generation and checking.
- Byte shifting.
- Repeated START.
- Optional clock stretching.
- Optional arbitration.

Pins:

- 2 bidirectional open-drain pins: SCL and SDA.
- Optional SMBus ALERT input.

Buffer:

- One byte is enough for a basic target.
- A small FIFO helps for block transfers.
- No full-message buffer is required by I2C itself.

Difficulty: 4/10. The frame is simple, but ACK, clock stretching, and arbitration
make it more subtle than SPI.

## JTAG

Facts:

- Four primary signals: TCK, TMS, TDI, TDO.
- Optional TRST and SRST.
- TAP state machine with 16 states.
- Instructions are shifted into the instruction register (IR).
- Data is shifted through the data register (DR).
- Common instructions: IDCODE, BYPASS, EXTEST, SAMPLE/PRELOAD.
- Scan length is defined by the selected instruction.
- No ACK and no negotiation.
- A target TAP receives TCK/TMS/TDI and drives TDO.
- A JTAG host drives TCK/TMS/TDI and receives TDO.

Core to implement:

- TAP state machine.
- IR shift and update.
- DR shift and update.
- IDCODE and BYPASS at minimum.
- Optional boundary scan.

Pins:

- Target: TCK input, TMS input, TDI input, TDO output.
- Host: TCK output, TMS output, TDI output, TDO input.
- Optional TRST input, SRST output.

Buffer:

- One IR and one DR register.
- No full-message buffer.

Difficulty: 5/10. The TAP state machine is well defined, but there are many states
and scan-chain details.

## SWD

Facts:

- Two primary signals: SWCLK and SWDIO.
- SWDIO is bidirectional.
- Line reset is a sequence of clocks with SWDIO high.
- Request packet: start, APnDP, RnW, address bits, parity, stop, park.
- Target responds with ACK: OK, WAIT, or FAULT.
- Data phase is 32 bits plus parity.
- Turnaround cycles are required between host and target driving.
- DP and AP registers provide debug access.
- Optional SWO for trace, and nRESET.
- No negotiation.

Core to implement:

- Line reset detection.
- Request packet parsing.
- ACK generation.
- Turnaround handling.
- Parity generation/checking.
- DP/AP register access at a basic level.

Pins:

- Target: SWCLK input, SWDIO bidirectional.
- Host: SWCLK output, SWDIO bidirectional.
- Optional SWO output, nRESET input/output.

Buffer:

- One 32-bit word/packet is enough.
- No full-message buffer.

Difficulty: 6/10. Fewer pins than JTAG, but bidirectional turnaround and ACK
handling add complexity.

## CAN

Facts:

- Differential bus: CANH and CANL.
- The ASIC connects to a CAN transceiver through TX and RX.
- Classic CAN data field: 0-8 bytes.
- CAN FD data field: up to 64 bytes.
- Bit stuffing after five identical bits.
- Arbitration is bit-wise by identifier.
- CRC field: 15 bits classic, 17 or 21 bits in FD.
- ACK slot: receivers drive the bus dominant to acknowledge.
- Error frames and error counters.
- Bit timing and sample point must be configured.
- Classic rates: 125 kbit/s, 250 kbit/s, 500 kbit/s, 1 Mbit/s.
- CAN FD can use a faster data phase.
- No negotiation; bit rate is configured.

Core to implement:

- Bit timing.
- SOF and frame fields.
- Bit stuffing/unstuffing.
- CRC.
- ACK slot.
- Arbitration.
- Error frame handling at a basic level.

Pins:

- TX output to transceiver.
- RX input from transceiver.
- Optional standby/error pins.
- The two bus pins are on the transceiver, not the ASIC.

Buffer:

- Buffer the frame for CRC/ACK.
- Classic: 8 bytes; FD: 64 bytes.
- This is small.

Difficulty: 7/10. The frame is short, but arbitration, bit stuffing, and error
handling are subtle.

## Low-speed USB

Facts:

- Low speed: 1.5 Mbit/s.
- Full speed: 12 Mbit/s.
- High speed: 480 Mbit/s; not practical without a PHY.
- Low/full speed use 3.3 V differential signaling on D+ and D-.
- No negative voltages.
- Low-speed device: 1.5 kOhm pull-up on D- to 3.3 V.
- Full-speed device: 1.5 kOhm pull-up on D+.
- Host provides 15 kOhm pull-downs on both lines.
- States: J, K, SE0, SE1.
- Low-speed idle is J: D- high, D+ low.
- Data uses NRZI: 0 is a transition, 1 is no transition.
- Bit stuffing after six consecutive 1s.
- SYNC pattern at packet start.
- PID, address, endpoint, frame number in tokens.
- CRC5 for tokens, CRC16 for data.
- EOP is SE0 for two bit times followed by J.
- Packets: token, data, handshake.
- Transactions and transfers are built from packets.
- Control transfers handle enumeration and descriptors.
- Low-speed max data packet is 8 bytes.
- Host controls the bus; the device responds.
- Device must handle reset, address assignment, and enumeration to be useful.

Core to implement:

- D+/D- bidirectional drive and tri-state.
- J/K/SE0 decode.
- NRZI encode/decode.
- Bit stuffing/unstuffing.
- SYNC, PID, CRC5/CRC16, EOP.
- Token decoding.
- ACK/NAK/STALL handshakes.
- Enumeration state machine.
- At least a minimal descriptor set.

Pins:

- D+ bidirectional.
- D- bidirectional.
- Optional VBUS sense input.
- Optional pull-up enable output.
- External series resistors and 1.5 kOhm pull-up.

Buffer:

- One packet at a time, up to 8 data bytes for low speed.
- Descriptor data for enumeration.
- No need to buffer an entire multi-packet transfer unless the application wants
  to.

Difficulty: 9/10. Electrically simple, protocol-heavy.

Reference implementation:

- `sekigon-gonnoc/Pico-PIO-USB` implements USB FS/LS host/device using 1 PIO,
  3 SMs, 32 instructions, 2 GPIO, and a 15 KB TinyUSB stack. PIO handles line
  edge detection, NRZI, and TX/RX bit timing; the CPU does bit stuffing, CRC5/16,
  packets, handshakes, and enumeration.
- This confirms low-speed USB can be direct on two 3.3 V pins. For TT, the bit
  engine can be small, but the 15 KB stack must be replaced with a minimal
  low-speed device/enumeration program.
- See [11-reference-implementations.md](11-reference-implementations.md).

## 10BASE-T Ethernet

Facts:

- 10 Mbit/s over twisted pair.
- Manchester encoding at a 10 MHz symbol rate.
- Uses two pairs: one transmit, one receive.
- 100 m nominal cable length.
- Full duplex is possible with a link partner that supports it.
- Half duplex uses CSMA/CD.
- Link integrity uses normal link pulses.
- Autonegotiation uses fast link pulse bursts.
- Autonegotiation and link pulses are PHY functions.
- The MAC sends and receives Ethernet frames.
- Ethernet MAC has no ACK; higher layers handle reliability.

Frame format:

```
7 bytes   0xAA          preamble
1 byte    10101011      SFD
6 bytes   destination MAC
6 bytes   source MAC
2 bytes   EtherType or length
46-1500   payload
4 bytes   FCS (CRC-32)
```

- Minimum frame: 64 bytes including FCS.
- Maximum frame: 1518 bytes without VLAN, 1522 with VLAN.
- Preamble and SFD are not included in the 64-byte minimum.
- Interframe gap: 96 bit times, 9.6 us at 10 Mbit.
- FCS covers destination MAC through payload.
- FCS is error detection, not authentication.
- A receiver drops frames with a bad FCS.

MAC-to-PHY interfaces:

- MII: 4 data bits, TX_CLK and RX_CLK at 2.5 MHz for 10M.
- RMII: 2 data bits, 50 MHz reference clock; 100M = 2 bits at 50 MHz, 10M uses
  the same reference clock with slower data. Common on LAN8720 modules.
- RGMII: 4 data bits DDR, TXC and RXC at 2.5 MHz for 10M.
- At 10/100, RGMII's second edge repeats the same nibble or is ignored; it does
  not carry a second nibble. At 1G, the second edge carries the upper nibble.
- GMII: 8 data bits; not used by the RTL8211F.
- MDIO/MDC: management interface for PHY registers.
- For a TT chip, MII at 2.5 MHz is much easier than RMII at 50 MHz. RGMII at
  2.5 MHz DDR is also possible but more complex than MII.

Reference implementations:

- `sandeepmistry/pico-rmii-ethernet` does 10M RMII with tiny PIO TX/RX programs
  plus CPU/DMA/LWIP. The PIO only handles RMII bit I/O; the CPU builds the
  preamble, padding, and CRC.
- `strags/pico-rmiieth` does 100M RMII on a 250 MHz overclocked RP2040 with 3 PIO
  SMs and 32-bit DMA. It shows why 100M is out of scope for TT.
- See [11-reference-implementations.md](11-reference-implementations.md).

MII pins, full duplex:

- Inputs: TX_CLK, RXD0-3, RX_DV, RX_CLK = 7.
- Outputs: TXD0-3, TX_EN = 5.
- Optional: RX_ER input, COL/CRS inputs, MDC output, MDIO bidirectional,
  PHY reset output.

RGMII pins, full duplex:

- Inputs: RXD0-3, RX_CTL, RXC = 6.
- Outputs: TXD0-3, TX_CTL, TXC = 6.
- Optional: MDC output, MDIO bidirectional, PHY reset output.

Important:

- If the PHY autonegotiates to 100M or 1G, the MII/RGMII clock changes.
- A 10M-only MAC must force the PHY to 10M over MDIO, or use a 10M-only peer.
- Directly driving the cable requires a differential driver, transformer,
  termination, receiver, and link/autonegotiation handling. A TT chip cannot do
  that with digital pins alone.
- The easy path is an external PHY and a MAC in the ASIC.

Buffer:

- Receive: buffer one frame, about 1.5 kB, to check FCS and drop bad frames.
- Transmit: stream if the length is known; compute FCS on the fly. A 2 kB buffer
  simplifies things.

Difficulty: 8/10 with an external PHY; 10/10 direct.

## ACK and negotiation by protocol

| Protocol | ACK/handshake | Negotiation |
|---|---|---|
| UART | No | No |
| SPI | No | No |
| I2C | ACK/NACK per byte | No |
| PS/2 | ACK bit | No |
| JTAG | No | No |
| SWD | ACK/WAIT/FAULT | No |
| CAN | ACK slot | No; bit rate configured |
| USB LS | ACK/NAK/STALL, enumeration | Enumeration, not speed negotiation |
| 10BASE-T | No MAC ACK | Autonegotiation is PHY-level |

The MCU is the host/loader/test partner. It should not implement the emulated
protocol for the ASIC. It can supply payload bytes and commands.

## Buffering summary

| Protocol | Full message buffer? | Typical storage |
|---|---|---|
| UART | No | 1-2 bytes |
| SPI | No | 1 byte/word |
| I2C | No | 1 byte |
| PS/2 | No | 1 byte |
| JTAG | No | IR/DR register |
| SWD | No | 32-bit packet |
| CAN | Yes, frame | 8 B classic, 64 B FD |
| USB LS | Per packet | 8 B data packet |
| 10BASE-T | Yes, receive frame | About 1.5 kB |