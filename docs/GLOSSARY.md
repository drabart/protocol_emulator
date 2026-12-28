# Glossary

Short IC and Tiny Tapeout terms for the team. CS-friendly, no analog/IC background assumed.

## Chip and process

| Term | Meaning |
|---|---|
| **ASIC** | Application-Specific Integrated Circuit. A chip made for one design, not reprogrammable in the field (except via its program here). |
| **FPGA** | Field-Programmable Gate Array. Reconfigurable logic used for prototyping. Not an ASIC. |
| **RTL** | Register-Transfer Level. The Verilog/SystemVerilog description of the design before synthesis. |
| **Synthesis** | Translating RTL into a gate-level netlist made of standard cells. Done by Yosys here. |
| **Netlist** | A list of connected cells/gates. `nl` = unpowered, `pnl` = with power pins. |
| **Standard cell** | A pre-designed logic gate or flip-flop from the PDK library. |
| **PDK** | Process Design Kit. The foundry's cell library, rules, models, and tech files. Here: IHP SG13CMOS5L (TT IHP 27a). |
| **Process node** | Manufacturing technology generation. Here: IHP 130 nm SG13CMOS5L (CMOS-only; SRAM macros symlinked from SG13G2). |
| **Foundry** | The factory that manufactures the chip. |
| **Tapeout** | Sending the final layout to the foundry for fabrication. |
| **Shuttle** | A shared multi-project wafer run where many designs are fabricated together. |
| **Tiny Tapeout (TT)** | The shuttle/template system used here. Designs share a chip and a pad frame. |
| **Tile** | Fixed-size unit of TT chip area. This project has an 8x4 tile slot (~1.0 mm²). |
| **Die** | The physical chip area. |
| **Core** | The logic area inside the die, excluding the pad ring/margins. |
| **Pad / pin** | Metal connection from the chip to the package/board. TT has digital IO pads only here. |
| **Macro** | A larger pre-designed block (for example an SRAM macro). |
| **SRAM** | Static RAM. Memory built from bit cells; harder to synthesize than logic. |

## Physical design and verification

| Term | Meaning |
|---|---|
| **Hardening** | Turning RTL into a manufacturable layout: synthesis, floorplan, place, route, checks, GDS. |
| **Flow** | The ordered sequence of hardening stages/steps (LibreLane's "Classic" flow here). |
| **Step / stage** | One operation in the flow. `runs/wokwi/01-...`, `02-...`, ... are these steps. |
| **Floorplan** | Assigning the die/core area, rows, pins, and power grid. |
| **Placement** | Choosing x/y positions for standard cells. |
| **CTS** | Clock Tree Synthesis. Building a balanced clock distribution tree. |
| **Routing** | Drawing metal wires and vias to connect cells. |
| **Metal layer** | One of the chip's wiring layers (Metal1, Metal2, ...). Higher layers are thicker/global. |
| **Via** | Vertical connection between two metal layers. |
| **PDN** | Power Delivery Network. The metal grid distributing VPWR/VGND. |
| **STA** | Static Timing Analysis. Checking setup/hold timing against the clock constraint. |
| **Setup / hold violation** | A path is too slow (setup) or changes too soon (hold). |
| **Timing closure** | Meeting all timing constraints. |
| **DRC** | Design Rule Check. Verifies the layout follows foundry geometry rules (spacing, width, enclosure, etc.). |
| **LVS** | Layout Versus Schematic. Verifies the extracted layout matches the intended netlist. |
| **Antenna check** | Checks long metal wires don't build up charge that damages thin gate oxides during fabrication. |
| **GDS / GDSII** | The final layout file format sent to the foundry. |
| **OASIS** | A newer/compact layout format, similar role to GDS. |
| **LEF** | Abstract cell/block view: size, pins, metal obstructions. |
| **DEF** | Physical design exchange format: placement and routing of a design. |
| **SPEF** | Extracted parasitic resistance/capacitance for timing. |
| **SDF** | Timing delays for gate-level simulation. |
| **SPICE** | Transistor-level circuit netlist/simulation format. |
| **Precheck** | Tiny Tapeout's automated submission checks before accepting a design. |
| **Filler cell** | Non-functional cell inserted to fill empty row space for manufacturing uniformity. |
| **Decap** | Decoupling capacitor cell, often used as filler, to stabilize power. |
| **Tap cell** | Well/substrate tie cell placed regularly in the rows. |

## Tools in this flow

| Term | Meaning |
|---|---|
| **Yosys** | Open-source RTL synthesis tool. |
| **LibreLane** | Open-source hardening flow manager (OpenLane successor) used by TT. |
| **OpenROAD** | Place-and-route, CTS, STA, and routing engine used by LibreLane. |
| **Magic** | Layout tool used here for streamout, DRC, SPICE extraction. |
| **KLayout** | Layout viewer and GDS/DRC/render tool. |
| **Netgen** | LVS comparison tool. |
| **Docker** | Container engine used to run LibreLane and its tools reproducibly. |
| **OSS CAD Suite** | Self-contained bundle of Icarus, Verilator, Yosys, SymbiYosys, GTKWave, etc. |
| **Verilator** | Fast Verilog simulator and linter. |
| **Icarus Verilog** | Verilog simulator used for cocotb tests here. |
| **cocotb** | Python library for driving/checking RTL simulations. |
| **Testbench** | Harness that drives inputs and checks outputs of a design. |
| **Gate-level simulation** | Simulating the post-synthesis netlist with standard-cell models, not RTL. |

## Tiny Tapeout workflow terms

| Term | Meaning |
|---|---|
| **TT demo board** | The RP2350-based board that hosts the chip and generates the clock. |
| **`ui_in` / `uo_out`** | Dedicated 8-bit input/output pins in the TT template. |
| **`uio_in` / `uio_out` / `uio_oe`** | Bidirectional pin input, output, and output-enable (0 = input, 1 = output). |
| **`ena`** | High when the design is selected/powered. |
| **`rst_n`** | Active-low reset. ASIC flops do not start at zero. |
| **Hard macro / blackbox** | A block treated as fixed geometry by the flow. |
| **`runs/wokwi`** | Default TT run directory name. "Wokwi" is a legacy template name, not part of the chip. |
| **`runs/wokwi/final`** | Final GDS, netlists, reports, and render after a successful run. |
