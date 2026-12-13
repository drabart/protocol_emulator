# test

Testbenches and cocotb tests go here.

Planned layout:

```
test/
  cocotb/        Python testbenches
  verilog/       Verilog testbenches and models
  vectors/       Frame, packet, and program test vectors
  Makefile       Local test entry point
```

Planned coverage:

- Host SPI register access and burst mode.
- Program load and readback.
- UART, SPI, I2C, PS/2, JTAG, SWD, CAN.
- USB low-speed packet and enumeration.
- Ethernet frame and FCS.
- Gate-level tests with the hardened netlist.

Current status: no tests yet.