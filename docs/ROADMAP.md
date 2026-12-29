# General project roadmap

## ASIC

 - [ ] Main CPU design
    - **Data:**
    - [ ] Register Block
        - [ ] Define size (how many, how large)
        - [ ] Interface, what are the select signals
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - [ ] Instruction + Data memory
        - [ ] Define size (how many, how large)
        - [ ] Interface, what are the select signals
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - **Logic:**
    - [ ] Decode
        - [ ] Define instruction set
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - [ ] ALU
        - [ ] Define operation set
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - [ ] Branch compare
        - [ ] Define instruction set
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - [ ] Control
        - [ ] Define select signals
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - **Other**
    - [ ] Program Loader
        - [ ] How long does it read
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench

- [ ] SPI Interface
    - [x] SPI payload TX/RX FIFOs
        - [x] Implement data, level and flush commands. See the [SPI command table](info.md#spi-command-bytes).
        - [x] Set the default depth to 128 bytes per queue with a configurable RTL parameter.
        - [x] Verify FIFO order, full and empty behavior, levels and independent flushes in the [SPI testbench](../test/payload_spi/tb.sv).
    - [x] Connect both payload streams to PE16 memory-mapped loads and stores and verify backpressure with an SPI-uploaded program.
    - [x] Implement mode 0, MSB-first byte transfers and chip-select framing in the [SPI shifter](../src/host_spi_shift.v).
    - [x] Implement the protocol parser for program uploads in the [host loader](../src/host_program_loader.v).
        - [x] Decode the read/write bit, register auto-increment bit and six-bit register address. See the [SPI command table](info.md#spi-command-bytes).
        - [x] Support device ID, version, loader status, address selection and streaming program writes and reads.
        - [x] Transfer one SRAM request at a time from the SPI clock to the core clock through a mailbox. Grant access after the SRAM self-test passes.
        - [x] Verify a full 2 KiB upload and readback with the RP2350 uploader in [RTL simulation](../test/test.py). The test also covers partial bytes, denied writes and address overrun.
    - [ ] Verify SPI timing after layout and characterize the maximum SCK rate on hardware.

- [ ] IO CPU
    - [ ] Clock divider
        - [ ] How accurate, what max division
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - [ ] FIFOs
        - [ ] How deep
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench

## Not ASIC

 - [ ] Define higher level language
 - [ ] Define instruction set
 - [ ] Write a compiler
 - [ ] Write program uploader
 - [ ] Write ASIC protocol API

## Docs

 - [ ] Document all decisions made (by hand)
 - [ ] Make a writeup
