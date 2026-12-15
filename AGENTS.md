# AGENTS.md

This repository's agent guide is `CLAUDE.md`.

Read `CLAUDE.md`, then `README.md`, then `docs/OVERVIEW.md`, `docs/INSTALL.md`, and `docs/GLOSSARY.md`, then the files in `slop_docs/` in numeric order.

Key rules:

- The ASIC is a programmable protocol emulator, not fixed protocol silicon.
- The RP2350 host SPI link is fixed; the emulated protocol side is programmable.
- The Tiny Tapeout chip cannot be an Ethernet or USB PHY.
- No Vivado IP or Xilinx primitives in the ASIC.
- Use `rst_n`; ASIC flops do not start at zero.
- Keep facts and proposals separate in documentation.