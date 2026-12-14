# 05 - Toolchain

This document recommends software for RTL, simulation, verification, FPGA
prototyping, and ASIC hardening.

## Short version

- RTL: Verilog-2001 or conservative SystemVerilog.
- Simulation: OSS CAD Suite (Verilator, Icarus Verilog, GTKWave), plus cocotb.
- Formal: SymbiYosys.
- FPGA: Vivado/Vitis, for prototyping only.
- ASIC: Tiny Tapeout IHP Verilog template + tt-support-tools + LibreLane +
  OpenROAD + Yosys + KLayout/Magic + IHP SG13CMOS5L PDK.
- Host tools: Python assembler/loader and Pico SDK or MicroPython for RP2350.
- PCB: KiCad for Pmods and test boards.

## RTL language

Recommended: Verilog-2001 or a conservative SystemVerilog subset.

Reasons:

- The Tiny Tapeout IHP Verilog template expects Verilog.
- Yosys and LibreLane support the synthesizable subset well.
- Generated or hand-written Verilog is easy to inspect and debug.
- Gate-level simulation is straightforward.
- Open-source collaboration is easier.

Avoid in synthesizable RTL:

- Advanced SystemVerilog verification constructs.
- Classes, dynamic arrays, queues, assertions in the synthesized core.
- Vendor-specific primitives.
- Vivado IP.
- Latches.
- Uninitialized state assumptions.

Hardcaml:

- Jane Street uses Hardcaml, so it can be a plus in the write-up.
- It generates Verilog that can go through the TT/LibreLane flow.
- It adds an OCaml toolchain and makes it harder for others to reproduce.
- Use it only if you are already comfortable with it.
- Verify the generated Verilog with the same open-source tools.

Other HDLs such as Amaranth or Chisel are possible if they generate portable
Verilog, but they add toolchain risk. For this project, Verilog is the
lowest-risk choice.

## Simulation and verification

Install the OSS CAD Suite:

- Verilator
- Icarus Verilog
- Yosys
- SymbiYosys (sby)
- GTKWave

Also install:

- Python 3.11 or newer.
- cocotb.
- pytest.
- A waveform viewer such as GTKWave or Surfer.

Recommended test flow:

1. Unit tests in cocotb for each protocol engine.
2. Directed tests for reset, framing, CRC, ACK, and error cases.
3. Constrained-random tests in Python for packet/frame generation.
4. Formal properties with SymbiYosys for state machines and handshakes.
5. Verilator lint with `--lint-only`.
6. Gate-level simulation after hardening.
7. FPGA-in-the-loop tests for real timing and external devices.

Useful cocotb extensions:

- cocotbext-uart
- cocotbext-spi
- cocotbext-i2c
- Protocol-specific Python models you write yourself

For Ethernet, generate frames in Python and compare against Wireshark captures.
For CAN, `python-can` can help on the host side if you have a USB-CAN adapter.

Formal targets:

- JTAG TAP state machine.
- I2C START/STOP/ACK.
- SWD turnaround and ACK.
- USB SIE packet handling.
- CAN bit stuffing and CRC.
- Host SPI command decoding.

## FPGA prototyping

Use Vivado for:

- Synthesis and implementation on PYNQ-Z2 or RK-ZYNQ7100-F.
- ILA/VIO debug.
- Timing checks at 60 MHz or the chosen clock.
- Testing with real Ethernet/USB/CAN hardware.
- Vitis or PYNQ/Linux for PS-side tests.

Use Vivado IP only as a test partner or reference:

- AXI IIC, AXI Uartlite, AXI Quad SPI, AXI CAN, AXI EthernetLite, etc.
- Vivado has fixed blocks for many protocols, but they are Xilinx-specific,
  proprietary, and not portable to the TT/IHP ASIC flow. Do not include them in
  the ASIC submission.

Pico reference projects:

- The Pico Ethernet/USB repositories are RP2040/RP2350 C/PIO projects built with
  the Pico SDK. They are architecture references for PIO/CPU/DMA splits, not
  part of the ASIC build. See
  [11-reference-implementations.md](11-reference-implementations.md).

Do not use Vivado IP or Xilinx primitives in the ASIC. Keep a portable RTL core
and separate FPGA/ASIC wrappers.

Example wrapper split:

- `core/` - portable protocol engine and host interface.
- `fpga/` - Xilinx-specific clocks, IODDR/IDDR, ILA, pin constraints.
- `asic/` - TT top level, IHP-compatible logic, no vendor primitives.

For RGMII, the FPGA wrapper may use `IDDR`/`ODDR`. The ASIC wrapper needs a
portable implementation.

## ASIC hardening

The current Tiny Tapeout IHP flow uses:

- Tiny Tapeout IHP Verilog template.
- `tt-support-tools`.
- LibreLane (successor to OpenLane).
- OpenROAD.
- Yosys.
- KLayout and Magic.
- IHP SG13CMOS5L PDK.
- Docker for the local hardening environment.
- GitHub Actions `tt-gds-action`.

Typical setup:

```sh
git clone <your-project>
cd <your-project>
git clone https://github.com/TinyTapeout/tt-support-tools tt

mkdir ~/ttsetup
python3 -m venv ~/ttsetup/venv
source ~/ttsetup/venv/bin/activate
pip install -r tt/requirements.txt

export PDK_ROOT=~/ttsetup/pdk
export PDK=ihp-sg13cmos5l
export LIBRELANE_TAG=3.1.0.dev8   # use the version from your GDS action

pip install librelane==$LIBRELANE_TAG
```

Hardening:

```sh
./tt/tt_tool.py --pdk $PDK --create-user-config
./tt/tt_tool.py --pdk $PDK --harden
./tt/tt_tool.py --pdk $PDK --print-warnings
```

Gate-level tests:

```sh
cd test
make -B GATES=yes
```

Viewing:

```sh
./tt/tt_tool.py --pdk $PDK --open-in-openroad
./tt/tt_tool.py --pdk $PDK --open-in-klayout
```

Use the exact LibreLane version from the `tt-gds-action` tag used by the project.
The version above is from the local-hardening guide at the time of writing and
may change.

## CI

Recommended GitHub Actions:

- RTL tests with cocotb/Verilator or Icarus.
- Lint with Verilator.
- GDS hardening with the TT action.
- Gate-level tests.
- Optional formal checks.

Keep the RTL tests fast enough for every push. Run hardening on tags or
manually if it is slow.

## Host tools

RP2350 side:

- Hardware SPI or PIO.
- DMA for bulk transfers.
- C/C++ with the Pico SDK, or MicroPython with the Tiny Tapeout SDK.
- A small Python library for the host PC if useful.

Assembler:

- Python is a good choice.
- Emit a binary image plus a debug map.
- Provide example programs for each protocol.
- Provide a disassembler or trace format if practical.

Test scripts:

- Python + pytest.
- cocotb for RTL.
- A simple SPI loader over a USB bridge or RP2350 for FPGA tests.

## PCB and test hardware

Use KiCad for:

- Ethernet PHY Pmod (MII or RGMII).
- USB low-speed breakout with series resistors, pull-up, and ESD protection.
- CAN transceiver Pmod.
- PS/2 level shifter.
- General level shifting and protection.

Check the PHY/transceiver I/O voltage against the FPGA bank voltage. PYNQ-Z2
Pmod headers are 3.3 V and not 5 V tolerant.

## What not to use

- Vivado IP in the ASIC.
- Xilinx primitives in portable RTL.
- Encrypted or proprietary netlists.
- Analog pads on the TT chip.
- A proprietary toolchain for the final GDS. Use the Tiny Tapeout flow.

## References

See [08-references.md](08-references.md).