# Sample testbench for a Tiny Tapeout project

This is a sample testbench for a Tiny Tapeout project. It uses [cocotb](https://docs.cocotb.org/en/stable/) to drive the DUT and check the outputs.
See below to get started or for more information, check the [website](https://tinytapeout.com/hdl/testing/).

## Setting up

1. Edit [Makefile](Makefile) and modify `PROJECT_SOURCES` to point to your Verilog files.
2. Edit [tb.v](tb.v) and replace `tt_um_drabart_protocol_emulator` with your module name.

For this repository, use the local OSS CAD Suite environment:

```sh
source ../tools/env-sim.sh
```

## How to run

To run the RTL simulation:

```sh
make -B
```

To run gate-level simulation, first harden your project. For IHP, copy the
unpowered netlist `../runs/wokwi/final/nl/{your_module_name}.nl.v` to
`gate_level_netlist.v`.

Then run:

```sh
source ../tools/env-sim.sh
make -B GATES=yes
```

If you wish to save the waveform in VCD format instead of FST format, edit tb.v to use `$dumpfile("tb.vcd");` and then run:

```sh
make -B FST=
```

This will generate `tb.vcd` instead of `tb.fst`.

## How to view the waveform file

Using GTKWave

```sh
gtkwave tb.fst tb.gtkw
```

Using Surfer

```sh
surfer tb.fst
```

## Unit tests

`register_block/` is a standalone cocotb unit test for
`src/cpu/decode/register_block.sv`, separate from the top-level pin test above:

```sh
source ../tools/env-sim.sh
make -C register_block -B
```

The parameters in `register_block/tb.v` (`WIDTH`, `SIZE`) must match the
constants at the top of `register_block/test_register_block.py`.

`alu/` tests the PE16 ALU directly, including every flag corner case:

```sh
source ../tools/env-sim.sh
make -C alu -B
```

`cpu/` is the PE16 integration test. It loads a program through the
instruction-memory loader port, runs the CPU until HALT, and checks all 16
registers plus the data-memory byte lanes:

```sh
source ../tools/env-sim.sh
make -C cpu -B
```
