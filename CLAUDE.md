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

- Process: IHP 130 nm SG13CMOS5L through Tiny Tapeout (TT IHP 27a, March 2027).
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
  - Register/FIFO style protocol, see slop_docs/04-host-spi.md.
- Programmable engine:
  - Architecture not chosen yet. Candidates: small CPU, PIO-like engines,
    microcoded FSMD, or a hybrid with a hard SPI host block and programmable
    protocol engines.
  - Proposed approach: derive the instruction set from protocol primitives,
    start larger, then shrink after synthesis/area measurements.
- External hardware allowed on Pmods:
  - Ethernet PHY for MII or RGMII.
  - CAN transceiver.
  - USB transceiver/PHY if used; low-speed USB can be direct.
- The MCU loads programs and supplies payload data. It must not implement the
  emulated link-layer protocol.
- Protocol ownership:
  - External PHY/transceiver: analog/line layer only.
  - TT chip: MAC/SIE, framing, CRC, bit stuffing, tokens, ACK/NAK/STALL,
    enumeration, error handling.
  - RP2350: loader, payload, optional higher-level demo stack (LWIP/TinyUSB).

## Read these first

1. README.md - short orientation.
2. docs/OVERVIEW.md - detailed project description and decisions.
3. docs/INSTALL.md - from-scratch Arch Linux install guide.
4. docs/GLOSSARY.md - IC/Tiny Tapeout terminology.
5. slop_docs/01-project.md - competition and scope.
6. slop_docs/02-protocols.md - protocol details, pins, buffering.
7. slop_docs/03-hardware-testing.md - board-specific testability.
8. slop_docs/04-host-spi.md - current host protocol draft.
9. slop_docs/05-toolchain.md - software and ASIC flow.
10. slop_docs/06-pin-budget.md - pin allocation.
11. slop_docs/07-open-questions.md - unresolved decisions.
12. slop_docs/10-architecture.md - CPU/PIO/FSM options, area budget, throughput.
13. slop_docs/11-reference-implementations.md - Pico Ethernet/USB references.
14. slop_docs/12-local-toolchain.md - local Tiny Tapeout setup and commands.

## Architecture and area facts

- Budget is about 32K logic cells (8x4 tiles, ~1K cells/tile), not 32K NAND
  gates. The real limit is IHP standard-cell area; leave routing/clock headroom.
- RP2350 has 3 PIO blocks, each with 4 SMs (12 SMs total). RP2040 has 2 blocks.
- Each PIO block has 32x16 instruction memory shared by 4 SMs, per-SM TX/RX
  FIFOs, two 32-bit shift registers, X/Y registers, PC, counters, clock divider,
  pin mapping, side-set, IRQ/DMA hooks.
- Rough estimates (verify by synthesis): one minimal PIO-like SM ~1.5K-4K
  gate-equivalents; one 4-SM PIO block ~10K-20K; all 3 blocks ~30K-60K.
- One simplified 4-SM block is plausible; two is tight; 12 SMs is out.
- A PIO-like engine or microcoded FSMD with 1-2 SMs is the realistic target.
- Start with a larger instruction set derived from protocol primitives, then
  shrink: fewer SMs, smaller program memory, shallower FIFOs, remove DMA/IRQ,
  remove fractional clock divider, simplify pin mapping.
- At 50 MHz (current): 10BASE-T = 40 cycles/byte (tight; CRC needs help), USB LS = ~267,
  CAN 1M = 400, I2C 400k ~1000, UART 115200 ~4340, SPI 25M ~16.
- 10BASE-T is the tight case; add hardware shift/FIFO and possibly a CRC unit.

## Reference implementations

- `sandeepmistry/pico-rmii-ethernet`: 10M RMII, RP2040 clocked from PHY 50 MHz
  REF_CLK, PIO at 5 MHz, TX `out pins,3`, RX `wait/in pins,2`, DMA, CPU builds
  preamble/pad/CRC, MDIO bit-banged, LWIP NO_SYS. PIO is tiny; CPU/DMA/LWIP do
  the MAC/framing/stack. Good 10M model.
- `strags/pico-rmiieth`: 100M RMII, 250 MHz overclock, 3 PIO SMs (clock IRQ,
  RX, TX), 32-bit DMA, packet queues, CPU builds preamble/FCS. Shows 100M is
  too demanding for TT.
- `sekigon-gonnoc/Pico-PIO-USB`: 1 PIO, 3 SMs, 32 instructions, 2 GPIO, 15 KB
  ROM/RAM TinyUSB. CPU pre-encodes TX into PIO PCs; RX has edge/EOP detector and
  NRZI decoder; CPU does bit stuffing, CRC5/16, packets, handshakes,
  enumeration. Good LS USB bit-timing model; stack must be much smaller for TT.
- External PHY/transceiver does physical/line only. Protocol logic belongs in
  the TT chip, not the RP2350 or an external MAC-integrated device.
- RMII is 2-bit at 50 MHz; MII at 10M is 4-bit at 2.5 MHz and is easier for TT.

## File map

- `docs/` - team-facing overview (`docs/OVERVIEW.md`), install guide (`docs/INSTALL.md`), glossary (`docs/GLOSSARY.md`), and Tiny Tapeout datasheet (`docs/info.md`).
- `slop_docs/` - agent/research notes. Keep facts separated from proposals.
- `info.yaml` - Tiny Tapeout metadata: 8x4 tiles, top module
  `tt_um_drabart_protocol_emulator`, 50 MHz currently.
- `src/` - RTL. `src/project.v` is the base addition design; `src/config.json` is
  the template LibreLane config. `src/user_config.json` and
  `src/config_merged.json` are autogenerated and gitignored.
- `src/cpu/` - PE16 CPU: package (`pe16_pkg.sv`), top (`pe16_cpu.sv`), control,
  fetch, decode/register file, execute/ALU, and data-memory access. The TT top
  still runs the SRAM bring-up self-test; the CPU is instantiated separately
  until the SPI loader is wired in.
- `test/` - cocotb testbench and Makefile. RTL test currently passes. `test/alu/`,
  `test/cpu/`, and `test/register_block/` are unit/integration tests.
- `hardware/` - Pmod and test-hardware notes. Currently no hardware files.
- `tools/` - local env/helper scripts: `env-sim.sh`, `env-asic.sh`,
  `run-rtl-tests.sh`, `run-harden.sh`.
- No GitHub Actions workflows are included. Do not add any unless explicitly
  requested.

## Local toolchain facts

- OSS CAD Suite default location `/opt/ttsetup/oss-cad-suite` (Icarus, Verilator,
  Yosys, SymbiYosys, GTKWave, bundled Python 3.11/cocotb).
- Python venv default location `/opt/ttsetup/venv` (Python 3.13, tt-support-tools deps +
  LibreLane 3.1.0rc1). Used for `tt_tool.py`/LibreLane, not Icarus/cocotb.
- PDK default location `/opt/ttsetup/pdk` (`ihp-sg13cmos5l`).
- `tt-support-tools` is a git submodule in `tt/`. Needed for `tt_tool.py` and
  the `tt/tech/ihp-sg13cmos5l/def/tt_block_8x4_pgvdd.def` template.
- Docker only for hardening. No Podman fallback. Set
  `LIBRELANE_CONTAINER_ENGINE=/usr/bin/docker` (env-asic.sh does this).
- Icarus/cocotb must use OSS CAD Suite's bundled Python/cocotb. Mixing the
  Python 3.13 venv with OSS `vvp` fails to initialize Python.
- RTL test: `./tools/run-rtl-tests.sh` (passes).
- Hardening: `./tools/run-harden.sh`. Generated `runs/` output is not tracked;
  hardening must be rerun in an environment with Docker, LibreLane, and the
  IHP PDK.
- `runs/` is generated output and gitignored. `runs/wokwi/` is the default TT
  run-directory name (Wokwi is a legacy template name, not part of the design).
- Gate-level: copy `runs/wokwi/final/nl/<top>.nl.v` to
  `test/gate_level_netlist.v` and run `make -B GATES=yes` with `env-sim.sh`.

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
- PDK: `ihp-sg13cmos5l` (TT IHP 27a). The SRAM views are the SG13G2 macros
  exposed through the `sg13cmos5l_sram` symlink; the CMOS5L PDN is custom
  because the macro pins are Metal4 and the PDN vertical layer is Metal4.
- Docker is required for local hardening. No Podman fallback.
- No GitHub Actions workflows are included. Do not add them unless explicitly asked.

Typical local hardening commands:

```sh
export PDK_ROOT=/opt/ttsetup/pdk
export PDK=ihp-sg13cmos5l
export LIBRELANE_CONTAINER_ENGINE="$(command -v docker)"
./tt/tt_tool.py --pdk $PDK --create-user-config
./tt/tt_tool.py --pdk $PDK --harden
./tt/tt_tool.py --pdk $PDK --print-warnings
```

LibreLane version currently installed: `3.1.0rc1`.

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
- Do not assume the Pico PIO programs alone are a MAC; the CPU/DMA do framing,
  CRC, queuing, and the software stack.
- Do not target 100 Mbit Ethernet. The RP2040 reference needs 250 MHz.
- Do not use RMII 50 MHz when MII 2.5 MHz is easier for TT.
- Do not put the emulated link layer in the RP2350 or an external MAC-integrated
  device.
- Do not copy the 15 KB TinyUSB or full LWIP stack into TT program memory.
- Do not use Vivado protocol IP in the ASIC. AXI IIC, AXI Uartlite, AXI Quad
  SPI, AXI CAN, AXI EthernetLite, etc. are FPGA test partners only.
- Do not hard-wire protocol-specific instructions such as UART_TX_BYTE or
  I2C_START; provide generic pin/shift/wait/branch primitives.

## Open tasks

- Choose architecture: CPU, PIO, microcoded FSMD, or hybrid.
- Derive initial instruction set from protocol primitives; start larger, shrink
  after synthesis.
- Measure a minimal PIO-like block with Yosys/LibreLane before committing.
- Decide whether to include a hardware CRC unit for 10BASE-T.
- Define program memory size and SRAM strategy.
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
