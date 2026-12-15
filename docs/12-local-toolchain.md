# 12 - Local Toolchain Setup

This document records the local Tiny Tapeout Verilog setup and how to run it.

## Repository template files

The repository now includes the Tiny Tapeout IHP Verilog template files:

```
info.yaml                     8x4 tiles, top module tt_um_drabart_protocol_emulator
src/project.v                 base design: uo_out = ui_in + uio_in, uio_in as inputs
src/config.json               template LibreLane config
test/tb.v                     Verilog testbench harness
test/test.py                  cocotb test
test/Makefile                 Icarus/cocotb test runner
test/requirements.txt         pytest + cocotb
test/tb.gtkw                  GTKWave layout
docs/info.md                  Tiny Tapeout project datasheet
.github/workflows/            test, gds, fpga, docs workflows
```

The base module is a toolchain bring-up design:

```verilog
assign uo_out  = ui_in + uio_in;
assign uio_out = 0;
assign uio_oe  = 0;
```

It uses `uio_in` as inputs so the input/input-output paths are not optimized
away. The testbench checks several addition cases, wrapping at 8 bits.

## Local environment in this workspace

Installed outside the repository:

- **OSS CAD Suite**: `~/ttsetup/oss-cad-suite`
  - Contains Icarus Verilog, Verilator, Yosys, SymbiYosys, GTKWave, and its own
    bundled Python 3.11 + cocotb 2.1.0.dev.
  - Release: `oss-cad-suite-linux-x64-20261215`.
- **Python venv**: `~/ttsetup/venv`
  - Python 3.13.12.
  - Contains tt-support-tools requirements and LibreLane `3.1.0rc1`.
  - Used for `tt_tool.py` and LibreLane, not for Icarus/cocotb.
- **PDK**: `~/ttsetup/pdk`
  - IHP `ihp-sg13cmos5l`, downloaded by LibreLane/ciel.
- **tt-support-tools**: cloned in `tt/` (ignored by git; re-clone if missing).

Why two Python environments:

- OSS CAD Suite's `vvp` wrapper sets `PYTHONHOME` to its own tree and expects
  its bundled Python/cocotb. Running it with the Python 3.13 venv fails to
  initialize cocotb.
- LibreLane and `tt_tool.py` are installed in the venv.

Helpers:

```sh
source tools/env-sim.sh    # OSS CAD Suite first in PATH; PDK_ROOT + PDK
source tools/env-asic.sh   # venv first; selects docker if usable, else podman
```

## Docker vs Podman

The system Docker daemon is not running and the user is not in the `docker`
group, so local hardening uses rootless **Podman**:

```sh
export LIBRELANE_CONTAINER_ENGINE="$(command -v podman)"
```

LibreLane supports Podman when `LIBRELANE_CONTAINER_ENGINE` is set or when
Docker is unavailable.

## Run RTL tests

```sh
./tools/run-rtl-tests.sh
```

or manually:

```sh
source tools/env-sim.sh
cd test
make -B
```

Expected result:

```text
TESTS=1 PASS=1 FAIL=0
```

Waveform: `test/tb.fst`.

## Run local hardening

```sh
./tools/run-harden.sh
```

or manually:

```sh
source tools/env-asic.sh
./tt/tt_tool.py --pdk "$PDK" --create-user-config
./tt/tt_tool.py --pdk "$PDK" --harden
./tt/tt_tool.py --pdk "$PDK" --print-warnings
```

This runs LibreLane in a Podman/docker container using the IHP PDK. GDS and
netlists are written under `runs/wokwi/`.

Note: the 8x4 tile template includes a large filler-cell array. On this machine
the flow reached the GDS step quickly, but the Magic DRC step was still running
after 5 minutes for this trivial design. The run was stopped at the 6-minute
mark. The intermediate GDS and render are available at:

- `runs/wokwi/58-klayout-streamout/tt_um_drabart_protocol_emulator.gds`
- `runs/wokwi/59-klayout-render/tt_um_drabart_protocol_emulator.png`

Run the hardening manually if you need the full `runs/wokwi/final/` directory
and gate-level netlist.

## Gate-level test

Once hardening completes, use the unpowered IHP netlist:

```sh
source tools/env-sim.sh
cd test
TOP_MODULE=$(cd .. && ../tt/tt_tool.py --pdk "$PDK" --print-top-module)
cp ../runs/wokwi/final/nl/$TOP_MODULE.nl.v gate_level_netlist.v
make -B GATES=yes
```

The Makefile loads the IHP standard-cell and I/O Verilog models and the
gate-level netlist.

## Viewing results

```sh
source tools/env-asic.sh
./tt/tt_tool.py --pdk "$PDK" --open-in-openroad
./tt/tt_tool.py --pdk "$PDK" --open-in-klayout
```

## CI workflows

The template workflows are included:

- `test.yaml`: RTL cocotb tests.
- `gds.yaml`: tt-gds-action build, precheck, gate-level test, viewer.
- `fpga.yaml`: optional TT ASIC simulator on ICE40UP5K.
- `docs.yaml`: documentation build.

The CI uses `tt-gds-action@ttihp27a` and `pdk: ihp-sg13cmos5l`, which selects
LibreLane `3.1.0rc1`.

## Current status

- RTL test: **passing**.
- Local hardening: **attempted**; flow reached GDS/KLayout streamout and was in
  Magic DRC after 5 minutes. Intermediate GDS exists.
- Final `runs/wokwi/final/` and gate-level run: not completed yet.