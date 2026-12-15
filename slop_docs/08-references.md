# 08 - References

## Competition

- Tiny Tapeout competition page:
  https://www.tinytapeout.com/competitions/jane-street-tt-protocol-emulator/
- Jane Street announcement and FAQ:
  https://blog.janestreet.com/protocol-emulator-asic-competition/
- Tiny Tapeout competition page:
  https://tinytapeout.com/competitions/jane-street-tt-protocol-emulator/
- Jane Street blog:
  https://blog.janestreet.com/protocol-emulator-asic-competition/

## Tiny Tapeout flow

- Local hardening guide:
  https://tinytapeout.com/guides/local-hardening/
- Testing your design:
  https://tinytapeout.com/hdl/testing/
- IHP Verilog template:
  https://github.com/TinyTapeout/ttihp-verilog-template
- Support tools:
  https://github.com/TinyTapeout/tt-support-tools
- GDS GitHub Action:
  https://github.com/TinyTapeout/tt-gds-action
- Demo PCB:
  https://github.com/TinyTapeout/tt-demo-pcb
- Tech specs and pinouts:
  https://tinytapeout.com/specs/
  https://tinytapeout.com/specs/pcb-etr/
  https://tinytapeout.com/specs/pinouts/
- LibreLane documentation:
  https://librelane.readthedocs.io/en/latest/

## Open-source EDA

- OSS CAD Suite:
  https://github.com/YosysHQ/oss-cad-suite-build
- Verilator:
  https://github.com/verilator/verilator
- Icarus Verilog:
  https://github.com/steveicarus/iverilog
- Yosys:
  https://github.com/YosysHQ/yosys
- SymbiYosys:
  https://github.com/YosysHQ/sby
- cocotb:
  https://github.com/cocotb/cocotb
- KLayout:
  https://www.klayout.de/
- Magic:
  https://opencircuitdesign.com/magic/
- IHP Open PDK:
  https://github.com/IHP-GmbH/IHP-Open-PDK

## Reference implementations

- 10M RMII Ethernet on RP2040:
  https://github.com/sandeepmistry/pico-rmii-ethernet
- 100M RMII Ethernet on overclocked RP2040:
  https://github.com/strags/pico-rmiieth
- USB FS/LS host/device with PIO:
  https://github.com/sekigon-gonnoc/Pico-PIO-USB
- Pico SDK (RP2040/RP2350 headers and examples):
  https://github.com/raspberrypi/pico-sdk

Architecture notes and lessons from these projects:
[slop_docs/11-reference-implementations.md](11-reference-implementations.md).

## FPGA boards

### PYNQ-Z2

Community board documentation used for the facts in this repository:

- https://github.com/NeoChen1024/PYNQ-Z2

Verify against the TUL schematic and user manual before relying on a pin or PHY
detail. The important facts for this project are:

- RTL8211E-VL Ethernet PHY on PS GEM0, RGMII.
- TUSB1210 ULPI USB PHY on PS USB0.
- Pmod headers are 3.3 V, 200 Ohm series, not 5 V tolerant.

### RK-ZYNQ7100-F

Local files:

- `/home/drabart/Projects/fpga_vtx/FPGA_docs/english/8.RK-ZYNQ7100-F Development Board Materials/1_User Manual/RK-ZYNQ7100-F V1.0 Development Board User Manual (English).pdf`
- `/home/drabart/Projects/fpga_vtx/FPGA_docs/english/8.RK-ZYNQ7100-F Development Board Materials/2_Hardware Materials/1_hardware/ZYNQ7100-F V1.0 Schematic.pdf`
- `/home/drabart/Projects/fpga_vtx/FPGA_docs/english/8.RK-ZYNQ7100-F Development Board Materials/2_Hardware Materials/2_Chip Datasheets/ETH/`
  - RTL8211F-CG datasheet
  - HR911130A RJ45 datasheet

Important facts for this project:

- XC7Z100-2FFG900.
- PS Ethernet: RTL8211F-CG, RGMII on MIO16-27, MDC/MDIO on MIO52/53, 1.8 V.
- PL Ethernet: RTL8211F-CG U19, RGMII on PL bank 10/11, 3.3 V.
  - TXC Y22, RXC AF20, MDC AG19, MDIO AH19.
- USB: USB3320 ULPI PHY on PS USB.
- Both RJ45 jacks: HR911130A with integrated magnetics.

## Protocol references

- IEEE 802.3 (Ethernet): official standard is not free; use vendor PHY datasheets
  and public summaries for frame and MII/RGMII details.
- RTL8211F-CG datasheet (local, see RK board section) for RGMII timing and
  register details.
- RTL8211E-VL datasheet for PYNQ-Z2 RGMII straps and delays.
- USB 2.0 specification: official USB-IF document.
- CAN 2.0 and CAN FD specifications: Bosch and ISO references.
- I2C-bus specification: NXP UM10204.
- IEEE 1149.1 (JTAG) and ARM ADI (SWD) specifications.
- PS/2 keyboard/mouse interface descriptions from IBM and embedded references.

## Notes on sources

- Competition rules and dates can change. Re-read the official page before
  submitting.
- Board facts in this repository come from the local RK schematic and community
  PYNQ-Z2 documentation. Verify critical pins against the official schematic.
- The LibreLane version and PDK version must match the Tiny Tapeout action used
  by the project. Check `tt-gds-action/action.yml` at the tag in the project's
  workflow.