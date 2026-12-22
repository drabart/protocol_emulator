# Protocol Emulator ASIC

A programmable, open-source protocol emulator for the Jane Street / Tiny
Tapeout competition.

The chip is not a fixed UART/SPI/I2C/Ethernet block. It is a small programmable
pin engine: a program reads pins, drives pins, and counts cycles. The protocol
lives in the program, so the same silicon can speak protocols that did not exist
when the chip was fabricated.

This repository currently contains the toolchain bring-up design and project
documentation. The real protocol engine architecture is not implemented yet.

## Current state

- Tiny Tapeout IHP Verilog template integrated: 8x4 tiles, 50 MHz.
- Top module: `tt_um_drabart_protocol_emulator`.
- The RP2350 can load and verify up to 2 KiB over fixed SPI after the SRAM
  self-test passes. See [wiring and protocol](docs/info.md#loading-a-program)
  and the [MicroPython uploader](tools/rp2350_loader.py). The CPU is not yet connected.
- RTL test passing (`./tools/run-rtl-tests.sh`).
- Local hardening is not currently part of this checkout; generated `runs/`
  output is ignored and must be recreated with Docker.
- Gate-level testing and the real protocol engine are still to do.

## Repository layout

```
README.md                 This short overview
docs/
  OVERVIEW.md             Detailed project description and decisions
  INSTALL.md              Arch Linux toolchain installation guide
  GLOSSARY.md             IC / Tiny Tapeout terms for the team
  info.md                 Tiny Tapeout project datasheet
slop_docs/                Agent/research notes, protocols, architecture, references
info.yaml                 Tiny Tapeout metadata (8x4, top module, pins)
src/                      RTL (src/project.v) and LibreLane template config
test/                     cocotb testbench and Makefile
tools/                    Local environment and helper scripts
tt/                       Tiny Tapeout support-tools (git submodule)
hardware/                 Pmod and test hardware notes
```

## Quick start

```sh
# RTL simulation
./tools/run-rtl-tests.sh

# Local ASIC hardening (Docker required)
./tools/run-harden.sh

# View final layout (after sourcing the environment)
source tools/env-asic.sh
./tt/tt_tool.py --pdk "$PDK" --open-in-klayout
./tt/tt_tool.py --pdk "$PDK" --open-in-openroad
```

Fresh checkout with the tool submodule:

```sh
git clone --recurse-submodules <repo-url>
# or:
git submodule update --init --recursive
```

## Read next

- [docs/OVERVIEW.md](docs/OVERVIEW.md) - detailed goals, protocol summary, architecture and decision record.
- [docs/INSTALL.md](docs/INSTALL.md) - install OSS CAD Suite, Docker, venv, LibreLane and the PDK.
- [docs/GLOSSARY.md](docs/GLOSSARY.md) - concise IC/Tiny Tapeout terminology.
- [slop_docs/12-local-toolchain.md](slop_docs/12-local-toolchain.md) - how the local Tiny Tapeout flow works, config generation, `tt/`, `runs/`, runtime and resources.
- `slop_docs/` - protocol facts, host SPI draft, architecture options, Pico reference implementations.
