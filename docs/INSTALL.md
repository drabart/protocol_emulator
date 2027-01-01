# Installing the Local Toolchain on Arch Linux

This is a from-scratch guide for reproducing the local Tiny Tapeout IHP flow on
Arch Linux. It assumes an x86_64 machine with network access and enough disk
space (roughly 10 GB for OSS CAD Suite, the Python venv, the PDK, and the
LibreLane Docker image).

> **PDK note:** this guide targets TT IHP 27a, `ihp-sg13cmos5l`. The SRAM
> views are the SG13G2 macros exposed through the `sg13cmos5l_sram` symlink.
> The CMOS5L PDN needs a TopMetal1 landing layer for the Metal4 macro power
> pins; see `src/pdn_cfg.tcl`.

## Overview

The flow uses four separate pieces:

1. **OSS CAD Suite** - Icarus Verilog, Verilator, Yosys, SymbiYosys, GTKWave,
   and its bundled Python 3.11/cocotb. Used for RTL simulation.
2. **Python venv** - `tt-support-tools` dependencies and LibreLane. Used for
   `tt_tool.py` and the ASIC hardening flow.
3. **PDK** - IHP `ihp-sg13cmos5l`, placed in `/opt/ttsetup/pdk`.
4. **Docker** - the only supported container engine for LibreLane hardening.

Do not mix the OSS CAD Suite Python/cocotb with the venv Python. OSS CAD
Suite's `vvp` wrapper expects its own bundled Python 3.11; the venv is for
LibreLane/tt-support-tools.

## 1. System packages

Install the base tools:

```bash
sudo pacman -S --needed \
  base-devel git python uv docker \
  curl tar xz gtkwave \
  cairo librsvg pngquant
```

Notes:

- `uv` is used to create a Python 3.13 venv. Arch's default Python may be newer
  than what LibreLane's pinned dependencies support.
- `docker` is the only container engine used for hardening.
- `cairo`, `librsvg`, and `pngquant` are used by the GDS-to-PNG render path.
- `gtkwave` is optional; OSS CAD Suite also contains a waveform viewer.

Enable Docker and allow your user to run it:

```bash
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"
newgrp docker
docker info >/dev/null && echo "docker OK"
```

Log out and back in if `newgrp` is not enough for future shells.

## 2. Clone the repository and tt-support-tools

```bash
mkdir -p ~/Projects
cd ~/Projects
git clone --recurse-submodules <your-repo-url> protocol_emulator
cd protocol_emulator

# If already cloned without submodules:
git submodule update --init --recursive
```

`tt/` is a git submodule that provides `tt_tool.py` and the IHP DEF templates
used by hardening. It is not part of the chip design.

## 3. Install OSS CAD Suite and add it to PATH

Use Bash from the repository root for the remaining steps. For a fresh single-user
install, create a writable directory under `/opt` once. If you already have a
toolchain elsewhere, set `TTSETUP` to its absolute path in the shell settings
below and skip the installation steps for tools you already have.

```bash
sudo install -d -o "$(id -un)" -g "$(id -gn)" /opt/ttsetup
```

Add these lines once to `~/.bashrc` (or `~/.zshrc` for Zsh) and run them in
your current shell. Append the suite so its bundled Python stays behind the
system Python. The repository helpers select the right tools for each flow.

```bash
export TTSETUP=/opt/ttsetup
export PATH="$PATH:$TTSETUP/oss-cad-suite/bin"
```

Keep `$TTSETUP/venv/bin` out of your shell startup file. Install the suite
and reserve a directory for the PDK as your regular user.

```bash
mkdir -p "$TTSETUP/pdk"
curl -L --fail -o oss-cad-suite.tgz \
  https://github.com/YosysHQ/oss-cad-suite-build/releases/download/2026-12-15/oss-cad-suite-linux-x64-20261215.tgz
tar -xzf oss-cad-suite.tgz -C "$TTSETUP" && rm oss-cad-suite.tgz
command -v iverilog yosys
```

The release date/version should be checked against the latest release if you
are installing later. The important thing is that `iverilog`, `vvp`,
`verilator`, `yosys`, and the bundled cocotb are all present in one tree.

## 4. Create the Python venv and install LibreLane

Use `uv` to get Python 3.13 and create a seeded venv:

```bash
uv venv --python 3.13 --seed "$TTSETUP/venv"
source "$TTSETUP/venv/bin/activate"

pip install --upgrade pip
pip install -r tt/requirements.txt
pip install -r test/requirements.txt
pip install librelane==3.1.0rc1
```

`librelane==3.1.0rc1` matches the current Tiny Tapeout IHP template's pinned
LibreLane version. If the template updates its LibreLane version for
`ihp-sg13cmos5l`, use that version instead.

Check:

```bash
python --version
pip show librelane | sed -n '1,3p'
deactivate
```

## 5. Configure the environment

The repository provides two helpers:

- `tools/env-sim.sh` - OSS CAD Suite first in PATH, plus `PDK_ROOT` and `PDK`.
- `tools/env-asic.sh` - venv first, plus `PDK_ROOT`, `PDK`, and Docker as
  `LIBRELANE_CONTAINER_ENGINE`.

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

The ASIC helper sets these defaults. An existing `PDK_ROOT` takes precedence.

```bash
export PDK_ROOT="$TTSETUP/pdk"
export PDK="ihp-sg13cmos5l"
export LIBRELANE_CONTAINER_ENGINE="$(command -v docker)"
```

LibreLane should use Docker only for this repository.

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

- Pull `ghcr.io/librelane/librelane:3.1.0rc1` into Docker (several GB).
- Download the IHP `ihp-sg13cmos5l` PDK into `$PDK_ROOT` (roughly 1 GB).
- Run Yosys synthesis, OpenROAD place-and-route, Magic/KLayout checks, and GDS
  streamout inside the container.

Outputs appear under `runs/wokwi/`; `runs/` is generated and gitignored. The
name `wokwi` is only the legacy Tiny Tapeout run-directory name, not a tool in
the design.

For the 8x4 tile template, the design contains a large filler-cell array. Magic
DRC can take tens of minutes for even a small design. Final outputs are written
to `runs/wokwi/final/` after a successful run.

## 8. Gate-level test

After hardening finishes, locate the top module and copy the IHP unpowered
netlist:

```bash
TOP_MODULE=tt_um_drabart_protocol_emulator  # project.top_module in info.yaml
cp "runs/wokwi/final/nl/${TOP_MODULE}.nl.v" test/gate_level_netlist.v
./tools/run-rtl-tests.sh GATES=yes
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

## Generated files

`src/user_config.json` and `src/config_merged.json` are autogenerated by
`tt_tool.py --create-user-config` from `info.yaml`, `src/config.json`, and the
PDK settings in `tt/tech.py`. Do not edit them by hand. Edit `info.yaml` or the
documented top section of `src/config.json`, then rerun `--create-user-config`.

See `slop_docs/12-local-toolchain.md` for the full explanation of the config
flow, `tt/`, `runs/`, and the clock settings.

## Troubleshooting

### `Failed to import encodings module` or `Unexpected sys.executable`

You are running OSS CAD Suite's `vvp` with the venv Python/cocotb. Use:

```bash
source tools/env-sim.sh
cd test
make -B
```

Do not activate the venv for Icarus/cocotb.

### `docker info` fails

Ensure the Docker daemon is running and your user is in the `docker` group:

```bash
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"
newgrp docker
docker info
```

### `librelane` command not found or wrong Python

Make sure the venv is active and `tt` requirements are installed:

```bash
source "$TTSETUP/venv/bin/activate"
python -m pip show librelane
```

### PDK missing

Ensure `PDK_ROOT` points to a writable directory and let LibreLane/ciel
download the PDK on first harden. Only `PDK=ihp-sg13cmos5l` is used here.

### Hardening takes a long time

The 8x4 full-chip template includes tens of thousands of filler cells; Magic DRC
can take many minutes. Let it run in the background. The KLayout streamout GDS
is written before the slow Magic DRC step, and the final directory contains the
finished GDS after completion.

### `ModuleNotFoundError: No module named 'git'` from `tt_tool.py`

`tools/env-asic.sh` must be **sourced**, not executed. Running `./tools/env-asic.sh` exports variables only in a temporary subprocess, so the shell still uses the wrong Python. Use:

```sh
source tools/env-asic.sh
command -v python    # should be $TTSETUP/venv/bin/python
```

If Docker says permission denied, refresh your group membership in the current shell:

```sh
newgrp docker
source tools/env-asic.sh
```

## Final checklist

- [ ] `docker info` succeeds.
- [ ] In a fresh shell, `command -v iverilog` finds an executable.
- [ ] After `source tools/env-sim.sh`, it finds `$TTSETUP/oss-cad-suite/bin/iverilog`.
- [ ] `$TTSETUP/venv/bin/python` has librelane 3.1.0rc1.
- [ ] `PDK_ROOT` is set and writable.
- [ ] `tt-support-tools` exists in `tt/`.
- [ ] `./tools/run-rtl-tests.sh` passes.
- [ ] `./tools/run-harden.sh` produces `runs/wokwi/final/` GDS.
