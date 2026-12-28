# src

RTL goes here.

Current layout:

```
src/
  project.v                     Tiny Tapeout top: PE16 CPU + loader/status pins
  cpu/
    pe16_pkg.sv                 PE16 enums, structs, word/byte types, helpers
    pe16_cpu.sv                 CPU core (memory-agnostic buses)
    cpu_control.sv              Fetch/exec/load/halt control
    fetch/
      fetch.sv                  PC + instruction-memory request
      instruction_memory.sv     1024 x 16 wrapper (sim/tests)
    decode/
      decode.sv                 Instruction decode + register file
      register_block.sv          16 x 16 register file
    execute/
      execute.sv                Operand muxes + ALU
      alu.sv                    PE16 ALU
    memory_access/
      memory_access.sv          Effective-address byte lanes + data-memory request
      data_memory.sv            512 x 16 wrapper (sim/tests)
```

The SRAM macros are instantiated inside `instruction_memory`/`data_memory`,
which are used by the CPU's fetch and memory-access stages. `src/config.json`
uses the flattened hierarchical instance names
(`u_cpu.u_fetch.u_imem.sram_prog`,
`u_cpu.u_memory_access.u_dmem.sram_data`) for macro placement and PDN.

Planned layout for the full chip:

```
src/
  core/          Portable protocol engine, ISA, FIFOs, host SPI
  asic/          Tiny Tapeout top level and IHP-specific wrappers
  fpga/          FPGA top levels, Xilinx primitives, ILA/VIO
  common/        Shared packages, pin maps, parameters
```
