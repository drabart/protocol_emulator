# src

RTL goes here.

Planned layout:

```
src/
  core/          Portable protocol engine, ISA, FIFOs, host SPI
  asic/          Tiny Tapeout top level and IHP-specific wrappers
  fpga/          FPGA top levels, Xilinx primitives, ILA/VIO
  common/        Shared packages, pin maps, parameters
```

Do not put Vivado IP or Xilinx primitives in `core/` or `asic/`.

Current status: no RTL yet. See `docs/01-project.md` and `docs/07-open-questions.md`.