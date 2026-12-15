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
