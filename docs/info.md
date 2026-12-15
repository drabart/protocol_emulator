<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

Toolchain bring-up design for the programmable protocol emulator. It computes
the 8-bit sum of `ui_in` and `uio_in` and drives the result on `uo_out`. The
bidirectional pins are currently inputs only (`uio_oe = 0`).

This verifies the Tiny Tapeout flow, pinout, and testbench before the real
protocol engine and host SPI interface are added.

## How to test

Set `ui_in` and `uio_in`, then read `uo_out = (ui_in + uio_in) & 0xFF`.
`uio_out` and `uio_oe` should remain 0.

## External hardware

None.
