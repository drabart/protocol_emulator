# 13 - Installing the Local Toolchain on Arch Linux

This is a from-scratch guide for reproducing the local Tiny Tapeout IHP flow on
Arch Linux. It assumes an x86_64 machine with network access and enough disk
space (roughly 10 GB for OSS CAD Suite, the Python venv, the PDK, and the
LibreLane container image).

## Overview

The flow uses four separate pieces:

1. **OSS CAD Suite** - Icarus Verilog, Verilator, Yosys, SymbiYosys, GTKWave,
   and its bundled Python 3.11/cocotb. Used for RTL simulation and local checks.
2. **Python venv** - `tt-support-tools` dependencies and LibreLane. Used for
   `tt_tool.py` and the ASIC hardening flow.
3. **PDK** - IHP `ihp-sg13cmos5l`, placed in `~/ttsetup/pdk`.
4. **Container engine** - Podman (rootless) or Docker, used by LibreLane to run
   the hardening tools (Yosys, OpenROAD, Magic, KLayout, netgen, ...).

Do not mix the OSS CAD Suite Python/cocotb with the venv Python. OSS CAD
Suite's `vvp` wrapper expects its own bundled Python 3.11; the venv is for
LibreLane/tt-support-tools.

## 1. System packages

Install the base tools:

```bash
sudo pacman -S --needed \
  base-devel git python uv podman shadow \
  curl tar xz gtkwave \
  cairo librsvg pngquant
```

Notes:

- `uv` is used to create a Python 3.13 venv. Arch's default Python may be newer
  than what LibreLane's pinned dependencies support.
- `podman` is used for hardening when the Docker daemon is not available.
  `shadow` provides `newuidmap`/`newgidmap` for rootless Podman.
- `cairo`, `librsvg`, and `pngquant` are used by the template's GDS-to-PNG
  render path.
- `gtkwave` is optional; OSS CAD Suite also contains a waveform viewer.

Docker is optional. If you prefer Docker over Podman:

```bash
sudo pacman -S --needed docker
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"
```

Log out and back in (or run `newgrp docker`) before using Docker without sudo.
The repository helper scripts automatically use Docker if `docker info` works,
otherwise Podman.

Check the container engine:

```bash
podman info >/dev/null && echo "podman OK"
# or, if using Docker:
docker info >/dev/null && echo "docker OK"
```

## 2. Clone the repository and tt-support-tools

```bash
mkdir -p ~/Projects
cd ~/Projects
git clone <your-repo-url> protocol_emulator
cd protocol_emulator

# Local clone of Tiny Tapeout support tools (gitignored)
git clone --depth 1 https://github.com/TinyTapeout/tt-support-tools tt
```

The GitHub Actions workflows check out `tt-support-tools` themselves; this
local clone is for the local commands.

## 3. Install OSS CAD Suite

Download a current Linux x64 release and unpack it under `~/ttsetup`:

```bash
mkdir -p ~/ttsetup
cd ~/ttsetup
curl -L --fail -o oss-cad-suite.tgz \
  https://github.com/YosysHQ/oss-cad-suite-build/releases/download/2026-12-15/oss-cad-suite-linux-x64-20261215.tgz
tar -xzf oss-cad-suite.tgz
rm oss-cad-suite.tgz
```

The release date/version should be checked against the latest release if you
are installing later. The important thing is that `iverilog`, `vvp`,
`verilator`, `yosys`, and the bundled cocotb are all present in one tree.

Do not put the OSS CAD Suite `python`/`cocotb` and the venv in the same PATH
prefix. Use the repository's `tools/env-sim.sh` for simulation.

## 4. Create the Python venv and install LibreLane

Use `uv` to get Python 3.13 and create a seeded venv:

```bash
uv venv --python 3.13 --seed ~/ttsetup/venv
source ~/ttsetup/venv/bin/activate

pip install --upgrade pip
pip install -r tt/requirements.txt
pip install -r test/requirements.txt
pip install librelane==3.1.0rc1
```

`librelane==3.1.0rc1` matches the `tt-gds-action@ttihp27a` workflow used by the
template. If the workflow action tag changes, check its `action.yml` for the
default `LIBRELANE_VERSION` for `ihp-sg13cmos5l`.

Check:

```bash
python --version
pip show librelane | sed -n '1,3p'
```

## 5. Configure the environment

The repository provides two helpers:

- `tools/env-sim.sh` - OSS CAD Suite first in PATH, plus `PDK_ROOT` and `PDK`.
- `tools/env-asic.sh` - venv first, plus `PDK_ROOT`, `PDK`, and container engine
  selection.

Example:

```bash
source tools/env-sim.sh
iverilog -V | head -1
verilator --version
yosys -V
cocotb-config --version
```

Example for the ASIC flow:

```bash
source tools/env-asic.sh
python --version
python -m pip show librelane | sed -n '1,3p'
echo "PDK=$PDK PDK_ROOT=$PDK_ROOT"
echo "engine=$LIBRELANE_CONTAINER_ENGINE"
```

The key environment variables are:

```bash
export PDK_ROOT="$HOME/ttsetup/pdk"
export PDK="ihp-sg13cmos5l"
export LIBRELANE_CONTAINER_ENGINE="$(command -v podman)"   # or docker
```

If `LIBRELANE_CONTAINER_ENGINE` is unset, LibreLane tries Docker first and
Podman second.

## 6. Verify RTL tests

```bash
./tools/run-rtl-tests.sh
```

Expected result:

```text
TESTS=1 PASS=1 FAIL=0
```

This runs `make` in `test/` with Icarus Verilog and the cocotb bundled in OSS
CAD Suite.

## 7. Run local hardening

```bash
./tools/run-harden.sh
```

This runs:

```bash
./tt/tt_tool.py --pdk "$PDK" --create-user-config
./tt/tt_tool.py --pdk "$PDK" --harden
./tt/tt_tool.py --pdk "$PDK" --print-warnings
```

The first run will:

- Pull `ghcr.io/librelane/librelane:3.1.0rc1` into Podman/Docker (several GB).
- Download the IHP `ihp-sg13cmos5l` PDK into `$PDK_ROOT` (roughly 1 GB).
- Run Yosys synthesis, OpenROAD place-and-route, Magic/KLayout checks, and GDS
  streamout inside the container.

The GDS and intermediate files appear under `runs/wokwi/`.

Note: with the 8x4 tile template, the design contains a large filler-cell array.
On the development machine the Magic DRC step was still running after 5-6
minutes for the tiny base design. The KLayout streamout GDS is written earlier,
for example:

```text
runs/wokwi/58-klayout-streamout/tt_um_drabart_protocol_emulator.gds
```

## 8. Gate-level test

After hardening finishes, locate the top module and copy the IHP unpowered
netlist:

```bash
source tools/env-sim.sh
cd test
TOP_MODULE=$(cd .. && ../tt/tt_tool.py --pdk "$PDK" --print-top-module)
cp "../runs/wokwi/final/nl/${TOP_MODULE}.nl.v" gate_level_netlist.v
make -B GATES=yes
```

IHP standard cells have no power pins in the model, so use the `nl` netlist, not
the powered `pnl` netlist.

## 9. Optional checks and viewers

```bash
source tools/env-asic.sh
./tt/tt_tool.py --pdk "$PDK" --open-in-openroad
./tt/tt_tool.py --pdk "$PDK" --open-in-klayout
./tt/tt_tool.py --pdk "$PDK" --create-png
```

## Troubleshooting

### `Failed to import encodings module` or `Unexpected sys.executable`

You are running OSS CAD Suite's `vvp` with the venv Python/cocotb. Use:

```bash
source tools/env-sim.sh
cd test
make -B
```

Do not activate the venv for Icarus/cocotb. OSS CAD Suite's `vvp` wrapper sets
its own Python environment.

### `docker info` fails / Docker daemon inactive

Use Podman:

```bash
export LIBRELANE_CONTAINER_ENGINE="$(command -v podman)"
```

The repository's `tools/env-asic.sh` does this automatically when Docker is not
usable.

### `librelane` command not found or wrong Python

Make sure the venv is active and `tt` requirements are installed:

```bash
source ~/ttsetup/venv/bin/activate
python -m pip show librelane
```

### PDK missing

Ensure `PDK_ROOT` points to a writable directory and let LibreLane/ciel
download the PDK on first harden. Only `PDK=ihp-sg13cmos5l` is used here.

### Hardening takes a long time

The 8x4 full-chip template includes tens of thousands of filler cells; Magic DRC
can take many minutes. Let it run in the background. The KLayout streamout GDS
is written before the slow Magic DRC step.

### GitHub Actions

The workflows use `TinyTapeout/tt-gds-action@ttihp27a` with
`pdk: ihp-sg13cmos5l`. That action installs LibreLane 3.1.0rc1 and runs
`tt-support-tools` itself. Local hardening uses the same tools, just faster to
iterate on.

## Final checklist

- [ ] `podman info` or `docker info` succeeds.
- [ ] `~/ttsetup/oss-cad-suite/bin/iverilog` works.
- [ ] `~/ttsetup/venv/bin/python` has librelane 3.1.0rc1.
- [ ] `PDK_ROOT` is set and writable.
- [ ] `tt-support-tools` exists in `tt/`.
- [ ] `./tools/run-rtl-tests.sh` passes.
- [ ] `./tools/run-harden.sh` produces `runs/wokwi/...` GDS.