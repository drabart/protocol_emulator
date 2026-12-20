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
    - [ ] FIFOs
        - [ ] How deep
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench
    - [ ] Protocol parser
        - [ ] Interface, what are inputs and outputs
        - [ ] Write Verilog implementation
        - [ ] Create test bench
        - [ ] Validate working with test bench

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
