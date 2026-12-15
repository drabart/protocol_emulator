# 09 - Glossary

## Chip and flow terms

- **ASIC**: Application-Specific Integrated Circuit. Here, the Tiny Tapeout chip.
- **FPGA**: Field-Programmable Gate Array. Used for prototyping.
- **TT**: Tiny Tapeout.
- **PDK**: Process Design Kit. The IHP SG13CMOS5L PDK is used here.
- **GDS**: The final layout file sent to the foundry.
- **Precheck**: Tiny Tapeout's automated checks before accepting a design.
- **Hardening**: Turning RTL into a GDS layout (synthesis, place, route, signoff).
- **LibreLane**: The open-source hardening flow used by current Tiny Tapeout IHP
  projects; successor to OpenLane.
- **OpenROAD**: Place-and-route engine used inside LibreLane.
- **Yosys**: Open-source synthesis tool.
- **KLayout / Magic**: Layout viewing and DRC/LVS tools.
- **cocotb**: Python testbench library for RTL simulators.
- **Verilator / Icarus Verilog**: Open-source Verilog simulators.
- **SymbiYosys (sby)**: Formal verification front end for Yosys.
- **Pmod**: Digilent-style 12-pin peripheral module connector.
- **RTL**: Register-Transfer Level hardware description.
- **Flop**: Flip-flop, a clocked storage element.
- **LUT**: Lookup table, FPGA logic primitive.

## Network and PHY terms

- **MAC**: Media Access Control. The Ethernet frame engine.
- **PHY**: Physical layer device. Converts digital MAC signals to the cable.
- **MII**: Media Independent Interface. 4-bit Ethernet MAC-PHY interface.
- **RMII**: Reduced MII. 2-bit interface with a 50 MHz reference clock.
- **GMII**: Gigabit MII. 8-bit interface.
- **RGMII**: Reduced GMII. 4-bit DDR interface.
- **MDIO / MDC**: Management data interface for PHY registers.
- **Autonegotiation**: PHY procedure to agree on speed, duplex, and pause.
- **Link pulse**: Idle signal used to maintain/detect a 10BASE-T link.
- **Manchester encoding**: 10BASE-T line code; one transition per bit.
- **FCS**: Frame Check Sequence. Ethernet CRC-32 at the end of a frame.
- **CRC**: Cyclic Redundancy Check. Error-detecting code.
- **Preamble**: Seven 0xAA bytes before an Ethernet frame.
- **SFD**: Start-of-Frame Delimiter, bit pattern 10101011.
- **IFG**: Interframe gap, 96 bit times.
- **CSMA/CD**: Carrier sense multiple access with collision detection; used in
  half-duplex Ethernet.
- **Full duplex**: Transmit and receive simultaneously; no collisions.
- **10BASE-T**: 10 Mbit/s Ethernet over twisted pair.
- **100BASE-TX**: 100 Mbit/s Ethernet over two pairs.
- **1000BASE-T**: 1 Gbit/s Ethernet over four pairs.

## Serial and debug protocol terms

- **UART**: Universal Asynchronous Receiver/Transmitter.
- **SPI**: Serial Peripheral Interface.
- **CS / SS**: Chip Select / Slave Select. Active-low SPI select.
- **SCLK**: SPI clock.
- **MOSI / MISO**: Master out/slave in and master in/slave out.
- **CPOL / CPHA**: SPI clock polarity and phase; define modes 0-3.
- **I2C**: Inter-Integrated Circuit, a two-wire bus.
- **SCL / SDA**: I2C clock and data.
- **ACK / NACK**: Acknowledge / not acknowledge.
- **Clock stretching**: A target holds SCL low to slow the master.
- **Arbitration**: Multi-master bus contention resolution.
- **PS/2**: Legacy keyboard/mouse two-wire interface.
- **JTAG**: IEEE 1149.1 boundary-scan/debug interface.
- **TAP**: Test Access Port, the JTAG state machine.
- **IR / DR**: Instruction register / data register in JTAG.
- **IDCODE**: JTAG device identification register.
- **BYPASS**: JTAG one-bit pass-through instruction.
- **SWD**: ARM Serial Wire Debug.
- **SWCLK / SWDIO**: SWD clock and bidirectional data.
- **DP / AP**: Debug Port / Access Port in ARM debug.
- **SWO**: Serial Wire Output, optional trace pin.
- **CAN**: Controller Area Network.
- **CANH / CANL**: Differential CAN bus lines.
- **CAN FD**: CAN with flexible data rate and up to 64 data bytes.
- **Bit stuffing**: Inserting an opposite bit after a run of identical bits.
- **ACK slot**: CAN bit where receivers acknowledge a frame.

## USB terms

- **USB LS / FS / HS**: Low speed (1.5 Mbit/s), full speed (12 Mbit/s), high
  speed (480 Mbit/s).
- **D+ / D-**: USB differential data lines.
- **VBUS**: USB 5 V bus power.
- **NRZI**: Non-return-to-zero inverted line coding used by USB.
- **SYNC**: USB packet synchronization pattern.
- **PID**: Packet identifier.
- **SE0**: Single-ended zero; both D+ and D- low.
- **J / K**: USB differential states.
- **EOP**: End of packet.
- **Token / data / handshake**: USB packet types.
- **ACK / NAK / STALL**: USB handshake responses.
- **Enumeration**: Host discovery and configuration of a USB device.
- **ULPI**: UTMI+ Low Pin Interface, a USB controller-PHY interface.
- **UTMI**: USB Transceiver Macrocell Interface.
- **HSIC**: High-Speed Inter-Chip USB.

## Tiny Tapeout host terms

- **RP2350**: Microcontroller on the Tiny Tapeout demo board; the proposed host.
- **IRQ**: Interrupt request.
- **FIFO**: First-in, first-out buffer.
- **Register map**: Addresses and bit fields exposed over the host interface.
- **Burst mode**: Multiple bytes transferred while CS stays low.
- **Auto-increment**: Address advances after each access.
- **Soft connect**: Controlling the USB pull-up to appear/disappear on the bus.

## Architecture and RP2040/RP2350 terms

- **PIO**: Programmable I/O, the RP2040/RP2350 peripheral with small state
  machines for cycle-accurate pin timing.
- **SM**: State machine, a PIO execution unit with its own program counter.
- **RP2040 PIO**: 2 blocks x 4 SMs, 32 instructions per block, 16-bit
  instructions.
- **RP2350 PIO**: 3 blocks x 4 SMs (12 SMs total), 32 instructions per block.
- **FSM**: Finite state machine.
- **FSMD**: Finite state machine with datapath (shifters, counters, timers).
- **Microcoded FSMD**: An FSMD whose control is a writable table or microcode;
  programmable after fabrication.
- **eFPGA**: Embedded FPGA fabric configured by a bitstream.
- **PLA**: Programmable logic array (AND/OR planes).
- **Transport-triggered architecture**: Program is a sequence of moves between
  functional units rather than load/store instructions.
- **Logic cell**: Rough Tiny Tapeout area unit, not equal to a 2-input NAND gate.
- **Gate equivalent**: Area normalized to a 2-input NAND gate; used for rough
  estimates.
- **RMII**: Reduced MII; 2 data bits with a 50 MHz reference clock.
- **LWIP**: Lightweight IP TCP/IP stack.
- **TinyUSB**: Open-source USB host/device stack.
- **DMA**: Direct Memory Access; moves bytes between peripherals and memory.
- **Packet queue**: Ring buffer of packets used by the Pico Ethernet projects.
- **Software MAC**: Ethernet MAC implemented in CPU/PIO software, not a fixed
  hardware block.
- **Line coding**: Encoding bits for the physical line (Manchester, MLT-3, NRZI).
- **Clock recovery**: Recovering a bit clock from the line signal.