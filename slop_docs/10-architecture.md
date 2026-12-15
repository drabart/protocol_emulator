# 10 - Architecture Options

This document records the architecture discussion and the area budget. It is a
proposal space, not a final decision.

## Area budget: cells, not gates

Tiny Tapeout gives an 8x4 tile allocation. The competition page suggests
budgeting about **1K logic cells per tile**, so about **32K logic cells** total,
and about 1.0 mm2 of nominal area.

Important qualifications:

- A "logic cell" is not the same as a 2-input NAND gate. The real limit is
  standard-cell area in the IHP SG13CMOS5L PDK.
- Leave room for clock-tree buffers, power, and routing. A realistic logic
  target is lower than 32K cells, perhaps 20-25K usable cells.
- Measure with Yosys and LibreLane early. FPGA LUT/FF counts are only a rough
  relative guide, not an ASIC gate count.

## RP2350 PIO size reference

RP2350 has **3 PIO blocks**, each with **4 state machines** (12 SMs total).
RP2040 has 2 PIO blocks (8 SMs). Each PIO block includes:

- 4 state machines.
- 32 x 16-bit instruction memory, shared by the 4 SMs.
- Per-SM TX/RX FIFOs (4 entries each in RP2040-style PIO).
- Two 32-bit shift registers per SM (input and output).
- X/Y scratch registers, PC, counters, clock divider.
- Pin mapping, side-set, input synchronizers, IRQ and DMA handshakes.

Rough order-of-magnitude estimates, not datasheet numbers:

| Block | Rough gate-equivalent |
|---|---:|
| One minimal PIO-like SM | ~1.5K-4K |
| One 4-SM PIO block with 32x16 program memory and FIFOs | ~10K-20K |
| All 3 RP2350 PIO blocks | ~30K-60K |
| TT 8x4 budget | ~32K logic cells, less after overhead |

Conclusion:

- A full RP2350 PIO subsystem is too big.
- One simplified 4-SM PIO block is plausible.
- Two blocks is tight.
- One or two simplified SMs, or a microcoded FSMD, is the realistic target.
- A small CPU plus one PIO engine is a possible hybrid if area allows.

## Temporal vs spatial designs

There are three broad families:

1. **Fixed logic**: hardwired FSMs or fixed protocol blocks. Small and fast, but
   not reprogrammable to new protocols.
2. **Temporal programmable engines**: CPU, PIO-like engine, microcoded FSMD.
   One engine executes steps over time. Program memory or control store defines
   behavior.
3. **Spatial programmable logic**: eFPGA/CPLD-like fabric. A bitstream
   configures LUTs, flip-flops, and routing. Flexible, but routing area is large
   and the toolchain is much more work.

For a general-purpose protocol emulator in 1 mm², the temporal options are the
practical ones. An eFPGA is a possible novel entry but a high-risk one.

## Architecture comparison

| Architecture | Program is | Area | Flexibility | Timing | Fit |
|---|---|---:|---|---|---|
| General CPU | Instructions in memory | Medium-high | Highest | Deterministic if no pipeline and 1-cycle instructions | Complex control, USB enumeration, higher layers |
| PIO-like engines | Tiny per-engine instructions, shift/pin ops | Medium | High for bit protocols | Deterministic | UART, SPI, I2C, PS/2, JTAG, SWD, CAN, Ethernet MAC timing |
| Microcoded FSMD / transition table | Control table + shared datapath | Low-medium | Medium | Deterministic | Simple protocols, low-area option |
| Hardwired FSM | Fixed next-state logic | Smallest | None for new protocols | Best | Only as fixed helper blocks; not the emulator core |
| eFPGA / CPLD fabric | Bitstream for LUTs and routing | High | Highest spatial | Good | Novel but risky in this area |
| PLA / product-term array | Programmable AND/OR planes | Low-medium | Medium | Good | Glue/control, not data paths |
| Bit-serial / stack machine | Narrow instructions or stack ops | Low | Medium | Good | Tiny area, low-speed protocols |
| Transport-triggered / dataflow | Moves between units | Medium | Medium-high | Good | Streaming/bridges, novel architecture |
| ROM waveform / LUT sequencer | Stored output pattern | Low | Low | Good | Fixed periodic signals, not general |

## CPU vs PIO-like engine

A PIO-like engine is a small CPU with a protocol-oriented instruction set and
hardware assists. The difference is what is in hardware versus firmware.

| Feature | General CPU | PIO-like engine |
|---|---|---|
| Control | PC, branches, calls/interrupts | PC, simple branches, usually no calls |
| ALU | General add/sub/logic/shift/compare | Minimal; counters, bit shifts, compare-zero |
| Registers | General register file | Few scratch registers, hardware shift registers |
| Data movement | Load/store to memory | Dedicated IN/OUT to shift registers, FIFOs, pins |
| I/O | Memory-mapped or port I/O | Pin ops and side-set are first-class |
| Timing | Variable unless carefully designed | Deterministic, usually 1 cycle |
| Parallelism | One program per core, interrupts | Multiple independent SMs/PCs |
| Area | Larger | Smaller per engine |

A "minimal CPU with only the instructions needed for the protocols" is a PIO-like
engine or a microcoded FSMD, depending on how much general ALU and memory system
it has. That is a valid direction.

## FSM vs PIO vs FSMD

Most real "FSM" protocol controllers are actually **FSMDs**: a finite state
machine controlling a datapath of shift registers, counters, timers, and maybe
CRC.

- **Pure FSM**: good for simple control, but cannot count arbitrary lengths or
  hold data without extra datapath.
- **Hardwired FSM**: supports exactly one protocol; not appropriate as the main
  emulator core.
- **Programmable FSMD / microcoded FSM**: writable control table plus shared
  datapath. Small, deterministic, easy to verify. Good for UART, SPI, I2C, PS/2,
  JTAG, SWD, CAN. Less expressive for complex protocols.
- **PIO-like engine**: programmable FSMD with an instruction set. More flexible,
  slightly larger. Better for USB and Ethernet and unknown future protocols.

A good compromise is one or two PIO-like engines with shared shifters, counters,
timers, FIFOs, and an optional CRC unit.

## Throughput check at 50 MHz (current project clock)

| Protocol | Cycles per byte at 50 MHz | Notes |
|---|---:|---|
| 10BASE-T Ethernet | 40 | 5 cycles/bit. Tight. Needs efficient code or hardware CRC/shift help. |
| USB low-speed | ~267 | Plenty |
| CAN 1 Mbit/s | 400 | Plenty |
| UART 115200 | ~4340 | Trivial |
| I2C 400 kHz | ~1000 | Trivial |
| SPI 10 MHz | ~40 | Tight but okay with hardware shift |
| SPI 25 MHz | ~16 | Needs hardware shift/FIFO, not software bit-banging |

UART, SPI, I2C, PS/2, JTAG, SWD, CAN, and USB low-speed are comfortable for a
small engine. 10BASE-T is the one that needs care. CRC-32 in software may be too
slow for 10BASE-T unless optimized or accelerated; hardware CRC or dedicated
shift/FIFO logic is safer.

## Instruction set approach

The current proposal is to derive the instruction set from the protocol
primitives, start with a larger instruction set, and shrink it after measuring
area and usage.

Generic primitives to consider:

- Set, clear, toggle, and read a pin.
- Select pin groups and directions.
- Wait N cycles, wait for a pin level, wait for a pin edge.
- Shift in/out N bits with hardware bit counter.
- Push/pull FIFOs.
- Move data between registers.
- Increment/decrement counters.
- Compare, branch, conditional branch.
- Add/subtract/logic (at least a minimal ALU).
- Optional hardware CRC unit with selectable polynomial/width.
- Optional timer/clock divider.
- Optional interrupt/event flags.

Avoid protocol-specific instructions such as `UART_TX_BYTE`, `I2C_START`, or
`SPI_SHIFT`. Include the primitives so programs can implement those protocols and
new ones.

Instruction timing should be deterministic: one cycle for simple instructions,
known latency for waits and branches. Avoid a pipeline at first.

## Recommendation

1. Start with a simple, deterministic, PIO-like engine or microcoded FSMD.
2. Hard-wire the SPI host interface and registers/FIFOs.
3. Use 1-2 engines, not 12 SMs.
4. Include hardware shift registers, bit counters, timer, pin ops, FIFOs, and a
   small scratch register set.
5. Add a minimal ALU and branch logic.
6. Add a CRC unit if targeting 10BASE-T or if software CRC is too slow.
7. Measure with Yosys/LibreLane early and shrink features in this order:
   fewer SMs, smaller program memory, shallower FIFOs, remove DMA/IRQ, remove
   fractional clock divider, simplify pin mapping.
8. Write programs for UART/SPI/I2C first to validate the instruction set.

## Open questions

See [07-open-questions.md](07-open-questions.md). The main unresolved choices
are CPU vs PIO vs FSMD, program memory size, number of engines, and whether to
include a CRC unit.