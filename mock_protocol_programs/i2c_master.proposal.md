# I2C Master: Pseudocode and ISA Proposal

This is a concrete design proposal for the programmable pin engine, not a
committed ISA or RTL specification. The ASIC remains a general pin processor;
I2C behavior is entirely in this program.

> **Architecture update (checked against `docs/instruction_set.md`, the source of
> truth).** The processor is now PE16: a 16-bit fixed-length, two-address CPU
> with 16x16-bit registers, 16-bit ALU, branches/jumps/CALL/RET, and
> memory-mapped or load/store access to byte-addressed data memory. The current
> RTL provides 1024x16 instruction SRAM and 512x16 (1 KiB) data SRAM. PE16 has
> **no** PIO-style `PIN`, `SHIFT`, `WAIT`, `FIFO`, `TIMER`, or `EVENT`
> instructions, no shift/rotate/NOT/immediate-XOR opcodes, and no `PUSH`/`POP`.
> Pin, frame-tick, FIFO, and optional timer primitives therefore lower to
> ordinary PE16 loads/stores (`LB`/`SB`/`LW`/`SW`) to a memory-mapped IO
> peripheral plus ALU/branch polling loops. The peripheral address map is an
> RTL/ABI decision not yet defined in `instruction_set.md`; this document treats
> it as a provisional target contract. Data memory is addressable, so the
> compiler can store locals/spills in working memory instead of forbidding them;
> the 1 KiB limit is still enforced. `R14` is the link register and `R15` is the
> stack pointer by convention only; there is no hardware stack.

## Project fit

The project goal is a small, reprogrammable, cycle-timed pin engine. The RP2350
uses the fixed SPI host link to load programs and queue payload; the engine runs
one program at a time and implements the emulated protocol. On the current
direction the engine is PE16 (`docs/instruction_set.md`), a small 16-bit CPU
with registers, an ALU, data memory, and generic memory-mapped I/O; the
protocol behavior remains entirely in the program.

This example uses no runtime call stack and no transaction-sized buffer. Labels
and branches provide control flow; source macros expand inline and do not call
subroutines. Working variables and compiler spills may live in the 1 KiB data
memory; the only bulk payload storage is the host TX/RX FIFOs. The language
still has no pointers, heap, or arrays, so the small memory can be budgeted
statically.

## IO peripheral frame model and the `====` operator

The block diagram puts the pins behind an **IO Peripheral** that owns the clock
divider and the buffers between the CPU and the pads. The CPU does not sample a
pad combinationally on every instruction. Instead:

- The IO Peripheral's clock divider produces a periodic **frame tick** every
  `FRAME_CYCLES` engine clocks.
- On each frame tick the IO Peripheral latches the synchronized levels of all
  input-capable pins (the dedicated `in` pins and the input path of the `in/out`
  pins) into the **input frame buffer** and marks the frame as new. Pin inputs
  still go through a synchronizer; its fixed two-clock latency is much smaller
  than one frame and is included in the frame timing margin.
- The latched value is readable at **any time during that frame window**. Every
  read in the window returns the same sample, regardless of where the CPU is in
  its instruction stream. The next tick replaces the sample (or, if the RTL
  implements a deeper input FIFO, advances to the next frame; these examples
  assume the simple single-frame, "latest sample" contract).
- Reads that do not synchronize return the sample from the most recent tick,
  which may be up to one frame old. A program that needs a sample guaranteed to
  be captured after some event must synchronize to a new frame first.

This replaces the earlier assumption that pin inputs have no buffer and are
sampled only when the program executes `SAMPLE`, `IN`, a pin branch, or a pin
wait. That assumption made sampling instants depend on instruction timing and
made it easy to miss asynchronous pin changes while the CPU was busy (for
example while servicing the other direction of a UART or while blocked on a
host FIFO). With the frame buffer, the divider tick defines the sampling
instant and the CPU can read the result whenever it gets to it in that window.

The source language exposes the synchronization as the `====` operator:

- `====;` waits for the next new input frame (a fresh sample from the divider).
- `==== p` waits for the next new input frame and yields pin `p` from that
  frame. For example, `while ((==== SCL) == LOW) { }` waits through fresh frames
  until a buffered sample of SCL is high.
- `wait_frames(n)` waits for `n` new frames (sugar for `n` frame waits, or a
  counted `WAIT.FRAMES` form). When it returns, the buffered pins are from the
  newest frame.
- `pin.read()` returns the pin's value in the current buffered frame. It is
  stable for the whole frame window, so it is safe to read after any amount of
  computation in that frame.

In the PE16 target these all lower to polling the IO peripheral's "new input
frame" event flag and then reading the buffered input word with ordinary loads.
The source-level names `WAIT.NEW` / `WAIT.FRAMES` used below are shorthand for
that polling loop, not PE16 opcodes. The divider event is a latched flag, not an
asynchronous CPU interrupt: the CPU tests it with `LB`/`LW` and branches. The
flag is optionally visible to the host as status/IRQ for debugging. There are no
protocol-specific opcodes here: `====` is a generic input-frame synchronization
primitive lowered by the compiler.

The exact memory-mapped register addresses for pins, frame status, FIFOs, and
the clock divider are not specified by `docs/instruction_set.md` and still need
to be fixed with the RTL. The compiler keeps this in one target-definition
module so the source language and passes do not depend on the final addresses.

The pin output latches and directions are also owned by the IO Peripheral. Its
output writes have a fixed, documented latency (or can be committed on a frame
tick); the frame-based timing constants below leave margin for that fixed
latency. Output changes are still generated by the program, while input
sampling is driven by the divider.

Consequences for program design:

- Protocol timing is expressed in **frames**, not instruction cycles. A frame
  wait is a tight software poll loop on the divider's new-frame flag rather
  than a hardware sleep, so its own cycle cost is small but must still fit the
  timing budget.
- Sampling is independent of CPU instruction count within a frame. The CPU
  only has to finish its per-frame work before the next frame tick if it must
  observe every frame; a missed frame sets an overrun indication rather than
  silently shifting the sample instant.
- Blocking host FIFO operations also run as software poll loops, but the IO
  Peripheral keeps sampling. After unblocking, the first critical read must
  synchronize with `====` (or a fresh-frame wait) so it does not use a pre-stall
  sample.

## I2C host queue format

The host-facing TX and RX FIFOs are generic byte streams; the hardware does not
interpret their contents. The framing below is defined by the **I2C master
program and its matching host library**, not by the ISA or SPI interface.
Another program (for example the UART example) is free to define a different
byte contract, or none at all.

For this I2C master, one TX request contains a segment count followed by that
many segments:

```text
segment_count:u8
repeat segment_count times:
    addr_rw:u8       # bits 7:1 = 7-bit address; bit 0 = 0 write, 1 read
    length:u8        # number of bytes in this segment; zero is address-only
    write_data:u8[length]  # present only when addr_rw bit 0 is zero
```

The first segment starts with START. Each following segment starts with
repeated START, and the final segment ends with STOP. Repeating the address in
each segment permits combined write-then-read transactions and even an address
change at a repeated START. Restrict the sum of segment lengths to 255 bytes so
the example's byte-sized completion counter cannot overflow. The host is
responsible for submitting a well-formed frame.

For this I2C master, the RX FIFO is also a byte stream with tagged events (a
chosen convention of this program so early NACKs stay parseable):

```text
EV_DATA, byte               # emitted once for each received I2C byte
EV_DONE, status, bytes_done # one terminal event per request
```

`status` is `OK`, `NACK_ADDRESS`, `NACK_DATA`, or `BAD_SEGMENT_COUNT`.
`bytes_done` counts read bytes received or write bytes acknowledged. The event
tags make early NACKs parseable without buffering all read data until the end.
The RP2350 drains these events over SPI.

Blocking source-level FIFO operations (`PULL.BLOCK`/`PUSH.BLOCK` below, written
`tx.pull()`/`rx.push()` in source) poll the peripheral status and then access
the FIFO data register. They stall the CPU in that poll loop when TX is empty or
RX is full. A missing next write byte can therefore pause the bus between bytes
with SCL held low; the program never pauses halfway through a clocked byte. The
host may stream a frame, but should queue it promptly because some targets
impose transaction timeouts. Enqueuing the complete request before its first
START is the simplest host policy.

Pin reads always observe the last input frame latched by the IO Peripheral.
They are sampled at frame ticks, not at the instant a source pin read, a
pin-conditioned branch, or a frame wait executes. A program that needs a fresh
sample after releasing a pin or waiting through a blocking FIFO operation first
waits for a new frame with `====` / the frame-wait loop (or uses the equivalent
of `WAIT.PIN`, which polls fresh frames until the buffered pin matches the
requested level). The I2C master below uses the frame tick as its timing quantum
and samples SDA/SCL only from known fresh frames.

## PE16 target mapping (source of truth: `docs/instruction_set.md`)

The authoritative machine is PE16, not a PIO-like ISA. It has 16-bit fixed
instructions, 16x16-bit registers, a 16-bit ALU with `ADD`, `SUB`, `AND`, `OR`,
`XOR`, `MOV`, `CMP`, immediates `ADDI`/`ORI`/`MOVI`/`MOVH`, byte/word loads and
stores (`LB`/`SB`/`LW`/`SW`), conditional branches `Bcc` (conditions `EQ`, `NE`,
`CS`, `CC`, `MI`, `PL`, `GE`, `LT`), `JMP`, `CALL`, `JR`, `RET`, `HALT`, and
`NOP`. There are **no** shift, rotate, `NOT`, immediate `XOR`, `XORI`, `ANDI`,
or `CMPI` instructions in the authoritative minimal set, and no dedicated pin,
shift, wait, FIFO, timer, or event instructions.

The protocol primitives this example needs therefore map as follows:

| Primitive need | PE16 lowering |
|---|---|
| Data movement / arithmetic / bit tests | PE16 ALU and immediate instructions. Shifts, `~`, bit masks, and constant compares are synthesized with scratch registers and `ADD`/`AND`/`OR`/`XOR`/`CMP`; e.g. `~x` is `x XOR 0xFF` after loading `0xFF`, and left shift by one is `ADD x, x` followed by a width mask. |
| Pin read, output latch, output-enable | `LB`/`SB`/`LW`/`SW` to the provisional memory-mapped pin registers (buffered input word, output latch, direction/output-enable). No `PIN`/`PINDIRS`/`SAMPLE` opcode. |
| Shift bits in/out (MSB-first) | Software bit loops/macros using ALU/mask operations on a `u8` variable. Optional hardware shift registers, if ever added, would be MMIO, not a PE16 instruction. |
| Frame wait / fresh-pin wait | A poll loop: `LB` the frame status or buffered input register and `Bcc` back until the new-frame flag or required level is seen. The source forms `====`, `wait_frames()`, `WAIT.NEW`, `WAIT.PIN` are compiler macros, not instructions. |
| Host FIFO pull/push | A poll loop on the FIFO status MMIO byte followed by `LB`/`SB` on the data byte. Blocking and `TRY` are source-level modes of these sequences, not an opcode mode bit. |
| Optional timers/events | A future MMIO peripheral plus status polling/clear loops. No `TIMER`/`EVENT`/`WAIT.EVENT` opcodes exist in PE16. |
| Branching / counted loops | `Bcc` (±127 instruction words), `JMP` (absolute `addr12`), and `ADDI x, -1` followed by `Bcc NE` for decrement-and-branch. Long conditional branches need a `Bcc` over a `JMP` trampoline. |

PE16 has 16 registers (`R0`-`R13` general purpose; `R14` link register and
`R15` stack pointer by convention only), 1024x16 instruction SRAM, and 512x16
(1 KiB) byte-addressed data SRAM in the current RTL. There is no hardware stack;
`CALL` writes `R14` and nested calls must save it manually with stores. Data
memory is addressable working memory, so the compiler may keep locals, globals,
and spills there rather than rejecting spills; the 1 KiB total still has to be
budgeted. The program uses ordinary source variables `A`, `B`, `C`, `D`, `X`,
`TMP`, `OSR`, and `ISR`; on PE16 `OSR` and `ISR` are software `u8` variables, not
dedicated hardware registers. There is no protocol-specific instruction or
interrupt handler.

That is the I2C program's working set, not a claim that it is enough for every
program. The UART example needs independent TX and RX timing in addition to its
two shift bytes and state. Its simplest version uses independent TX/RX
countdowns in units of the shared IO frame tick (4-5 bits at 16x oversampling),
which is enough for a low-area baseline but couples the two directions to one
frame grid and asks the CPU to service a 16x tick. The proposed generic
timer/event extension below lets the two directions own independent phase and
baud timing without adding UART-specific hardware.

Output-enable in the following listing means the pin-direction/output-enable
bit (`1 = drive`, `0 = input/release`); the pseudocode mnemonic `PINDIRS` is
shorthand for an MMIO write to that register, not a PE16 instruction. Both I2C
pins have their output latches held low. Thus driving a zero means enabling the
output, and sending/releasing a one means disabling it. The program never
actively drives either line high. Input samples of the `in/out` pins still come
from the pad input path through the buffered input MMIO register, so releasing
SDA lets the master observe the target's ACK/NACK and releasing SCL lets it
observe clock stretching.

### Input-frame and wait semantics

These are source-level semantics; on PE16 each wait is lowered to a poll loop
over the memory-mapped frame-status/input registers.

- A frame tick latches all input-capable pins into the current input frame and
  raises the new-frame event. The frame stays valid until the next tick.
- Pin reads, samples, and pin-conditioned branches read the current buffered
  input word (via the MMIO input register). Multiple reads in one frame return
  the same value.
- A fresh-frame wait (`====;` / the shorthand `WAIT.NEW`) polls until a frame
  tick occurs after the poll begins, then returns, leaving the CPU in the new
  frame. `wait_frames(n)` / `WAIT.FRAMES n` waits for `n` such new frames
  (a counted poll loop or `n` repeated waits).
- `WAIT.PIN p, level` is equivalent to looping on a fresh frame and testing the
  freshly buffered pin until it equals `level`. It therefore never succeeds on a
  stale pre-release sample. The source form `p ==== level` (written
  `==== p` when only the fresh value is needed) lowers to this wait plus an
  ordinary buffered read.
- A cycle-wait helper for sub-frame timing can be synthesized as a software
  delay loop, but PE16 has no wait instruction; the I2C timing below uses whole
  frames so that every critical SDA/SCL sample is aligned to the divider tick.

### Optional generic timer/event extension

A free-running divider alone is a shared clock grid. It cannot give an
asynchronous receiver its own phase from a start edge, nor let a transmitter
begin at an arbitrary time without coupling both directions to the same tick.
For full-duplex asynchronous protocols such as UART, and for faster modes where
a 16x CPU polling loop would not fit in a frame, the IO Peripheral should offer
a small number of **generic timer/event channels** rather than a fixed UART
block:

- Each channel is a counter with a programmable period/reload (optionally
  fractional or remainder-carrying for exact baud rates) and a programmable
  first compare/delay.
- Its start/reset trigger is selectable between a software command and a
  selected pin edge (falling, rising, or both). The trigger is generic input
  capture/edge-start logic, not a UART start-bit instruction. While a channel is
  armed, an edge trigger clears/starts the counter and latches a started/event
  status; re-arming is explicit so data edges inside a frame cannot retrigger a
  running measurement.
- On each compare/carry the channel sets a latched pending event flag and can
  capture selected input pin(s) into a capture register (or optionally update a
  selected output latch/shadow bit). A capture value belongs to that event, so
  a late CPU reads the value sampled at the event rather than a newer pin
  level.
- Event flags are individually clearable and status-readable. A source-level
  `wait_event(mask)` polls the MMIO event flags until any selected flag is
  pending and returns the pending mask. Events from timers, pin edges, input
  frames, and host FIFO state can share the same mask. This is still a polling
  wait/flag mechanism in the program, not an asynchronous CPU interrupt or ISR,
  and it needs no new PE16 opcodes; the optional peripheral registers must be
  defined before this extension can be implemented.
- If a channel produces another event before the CPU clears/serviced the
  previous one, an overrun/missed-event status bit is set so a late program is
  detectable rather than silently losing time.

The smallest useful configuration for UART is two channels: RX armed on the RX
falling edge with first compare at half a bit and periodic compares at one bit,
capturing RX at each event; TX started by software when the start bit is
written, with periodic bit-boundary events (or an output shadow commit on each
event to remove CPU write jitter). Because each channel has its own phase and
reload, TX and RX do not share a frame grid or rounding error, and the CPU can
service bit events roughly every bit period instead of every oversample slot.
For higher baud rates or jitter-free TX, the same generic channels can clock a
shift register and bit counter, reducing CPU work to byte-level events; that
hardware remains useful for SPI and other serial protocols and is not
UART-specific.

The area cost of two counters/comparators and trigger muxes should be measured
before committing it. They can be omitted in a minimum first version (using
the shared frame-tick scheme in the UART example), or two full dividers can be
reduced to one shared base tick plus independent per-direction phase counters
when both directions use the same baud rate. The important separation is
between generic trigger/capture/timer/event primitives and protocol logic; the
program still decides framing, sampling policy, and state transitions. Two
dividers alone are not sufficient: the UART proposal also needs latched event
flags/acknowledgement, RX edge qualification and capture at the event instant,
TX output-jitter handling (or a generic shift/bit-count path), and a FIFO
wakeup event so the CPU can start TX without polling.

### FIFO operation semantics

Source-level FIFO operations are blocking or nonblocking modes lowered to MMIO
status/data sequences; PE16 has no FIFO opcode family:

- `PULL.BLOCK dst` polls TX status until nonempty, then reads one byte into
  `dst` (MMIO data read, `LB`/`LW`).
- `PUSH.BLOCK src` polls RX status until space is available, then writes one
  byte (MMIO data write, `SB`/`SW`).
- `PULL.TRY dst` checks TX status once; only if nonempty does it read one byte
  into `dst` and report success to the source program.
- `PUSH.TRY src` checks RX status once; only if there is space does it write one
  byte and report success.

The `TRY` forms compile to a short status-check/branch/data-access sequence and
produce a success value in a register; they are not single instructions. The
compiler branches on that value before using the result. The producer/consumer
FIFO operation must still be atomic at the peripheral contract level: the
status test and data access order must be specified so there is no lost-byte
race with the host. With a single engine consumer for TX and single engine
producer for RX, checking status before data access is safe as long as the host
only adds to TX and drains RX; the final MMIO ABI must state this explicitly.
I2C uses the blocking forms; asynchronous programs can use the `TRY` forms
without changing the host SPI interface. For brevity, bare `PULL` and `PUSH` in
the listing below mean `BLOCK`; they are pseudocode for the MMIO poll/access
sequences, not instructions.

Assembler conveniences such as `SEND_BYTE`, `ACK_SLOT`, and `DRAIN` are macros
expanded inline. They are not machine instructions and need no return address.
Timing constants are expressed in frames or engine-clock cycles as noted; the
frame-based constants include the frame sampling/detection latency and must be
checked against the selected clock divider and I2C mode.

## Proposed C-Style Source Language

The listing below is a low-level sketch of the source-level operations. A
programmer-facing language can look more like C while compiling to PE16
(`docs/instruction_set.md`) plus the provisional memory-mapped IO contract. It
is not C: types and control flow are deliberately restricted so the small
instruction and data memories can be budgeted statically.

The proposed rules are:

- `u8`/`u16` values are allocated by the compiler to PE16 `R0`-`R13` registers
  or to slots in the 512x16 data SRAM; there are no pointers, heap objects, or
  arrays in this source level. Locals may be spilled to data memory when
  registers run out, and the compiler reports register/spill and memory usage.
- `if`, `while`, `continue`, and `repeat` lower to branches (`Bcc`/`JMP`).
  Counted loops can lower to `ADDI -1` plus `Bcc NE`; loop bounds are explicit
  in the program. There is no `PUSH`/`POP` instruction; any stack use is
  explicit software address arithmetic in data memory.
- `tx.pull()` / `rx.push(value)` are blocking source operations and
  `tx.try_pop(into dst)` / `rx.try_push(value)` are nonblocking; they lower to
  MMIO status/data poll sequences with `LB`/`SB`/`LW`/`SW`, not a FIFO opcode.
  No scheduler or interrupt is implied.
- `pin.read()` reads the current buffered input frame from the MMIO input
  register, not the live pad. The compiler-provided symbol `====` is the
  input-frame synchronization operator: `====;` waits for the next frame, and
  `==== pin` waits for the next frame and returns that frame's pin sample.
  `wait_frames(n)` is the counted form. These lower to polling loops over the
  MMIO frame-status register plus ordinary buffered reads; they are not PE16
  instructions or protocol opcodes.
- `pin.drive_low()`, `pin.release()`, and `pin.read()` are generic pin
  operations lowered to MMIO stores/loads. For an open-drain pin, `release()`
  switches to input; it never drives a logic high. Output writes reach the pad
  through the IO Peripheral with fixed latency (or at a frame boundary if the
  RTL commits them there).
- `timer` objects are optional future MMIO resources, not part of the current
  `instruction_set.md` or the minimal compiler. If defined by RTL, fields such
  as `period`, `first`, `trigger`, and `capture` plus arm/start/stop/clear/read
  and `wait_event(mask)` would lower to MMIO accesses and polling loops.
- `@periodic(cycles)` is not required for this program and is deferred; PE16 has
  no `WAIT` instruction, so padding would be a calibrated delay loop if ever
  implemented. The I2C master below times itself from the hardware frame tick
  and `====`/`wait_frames`.
- `inline macro` bodies are expanded at compile time. They cannot recurse,
  allocate persistent locals, or return at runtime. There is no call stack.
- Locals and temporaries are allocated to PE16 registers when possible and may
  spill to data-memory slots; the compiler fails only when the 1 KiB data-memory
  budget is exceeded (or when a construct is unsupported).

Here is the same transaction flow in the proposed source style. `OSR`, `ISR`,
`TMP`, and `X` are explicit source variables; on PE16 there are no dedicated
hardware OSR/ISR shift registers, so the compiler allocates them like other
variables (and may spill them to data memory). The compiler must not introduce
hidden protocol state. The clock divider is configured to 50 engine cycles per
frame (1 us at 50 MHz) for this 100 kHz example by host/build metadata or an
MMIO initialization sequence defined with the RTL, not by an instruction.

```c
const u16 FRAME_CYCLES = 50; // 1 us at 50 MHz; programmed into IO divider
const u8 F_LOW = 5;          // about 5 us low
const u8 F_HIGH = 5;         // 5+ frames high after SCL is observed high
const u8 F_SAMPLE = 3;       // sample 3 frames after SCL is observed high
const u8 F_HIGH_TAIL = 2;    // remaining high frames (3 + 2 = 5)
const u8 F_START_HOLD = 5;
const u8 F_STOP_SETUP = 5;   // 5+ frames setup after SCL is observed high
const u8 F_BUS_FREE = 5;     // consecutive fresh frames with SCL and SDA high

const u8 EV_DATA = 0xD0;
const u8 EV_DONE = 0xD1;

pin<open_drain> SDA = pin_inout(0);
pin<open_drain> SCL = pin_inout(1);
fifo<u8> tx;
fifo<u8> rx;

reg<u8> A;  // addr_rw
reg<u8> B;  // segments remaining
reg<u8> C;  // bytes remaining in the current segment
reg<u8> D;  // bytes done
reg<bool> TMP;  // pin-sample temporary
counter X;
shift_out OSR;
shift_in ISR;

// Wait for a fresh frame whose buffered SCL sample is high.
inline macro wait_pin_high(pin p) {
    while ((==== p) == LOW) { }
}

inline macro send_byte_open_drain(u8 value) {
    OSR = ~value;
    repeat (8) {
        SDA.output_enable = OSR.shift_out(1);
        wait_frames(F_LOW);
        SCL.release();
        wait_pin_high(SCL);       // fresh frame observes rise / stretch
        wait_frames(F_HIGH);      // 5+ frames high (conservative)
        SCL.drive_low();
    }
    SDA.release();
}

inline macro clock_target_ack() {
    SDA.release();
    wait_frames(F_LOW);
    SCL.release();
    wait_pin_high(SCL);           // fresh frame; handles clock stretching
    wait_frames(F_SAMPLE);        // ends on a fresh frame
    TMP = SDA.read();             // buffered SDA from that frame
    wait_frames(F_HIGH_TAIL);
    SCL.drive_low();
}

inline macro clock_master_ack(bool acknowledge) {
    if (acknowledge) SDA.drive_low();
    else SDA.release();
    wait_frames(F_LOW);
    SCL.release();
    wait_pin_high(SCL);
    wait_frames(F_HIGH);
    SCL.drive_low();
    SDA.release();
}

inline macro start_or_repeated_start() {
    SDA.release();
    wait_frames(F_LOW);
    SCL.release();
    wait_pin_high(SCL);
    wait_frames(F_HIGH);
    SDA.drive_low();
    wait_frames(F_START_HOLD);
    SCL.drive_low();
}

inline macro stop_condition() {
    SCL.drive_low();
    SDA.drive_low();
    wait_frames(F_LOW);
    SCL.release();
    wait_pin_high(SCL);
    wait_frames(F_STOP_SETUP);
    SDA.release();
    wait_frames(F_BUS_FREE);
}

// Clock eight SDA bits into ISR, MSB first; leaves SCL low after the byte.
inline macro read_bits_open_drain(pin p, u8 count, into ISR) {
    repeat (count) {
        SCL.drive_low();
        wait_frames(F_LOW);
        SCL.release();
        wait_pin_high(SCL);       // fresh sample of SCL, including stretching
        wait_frames(F_SAMPLE);    // still ends on a fresh frame
        ISR = (ISR << 1) | p.read(); // read buffered SDA from that frame
        wait_frames(F_HIGH_TAIL);
    }
    SCL.drive_low();
}

inline macro discard(u8 count) {
    while (count != 0) {
        OSR = tx.pull();
        count--;
    }
}

inline macro abort_and_drain(status, bool discard_current_write) {
    if (discard_current_write) discard(C);
    B--;  // current segment is handled
    while (B != 0) {
        A = tx.pull();
        C = tx.pull();
        if (A.bit(0) == WRITE) discard(C);
        B--;
    }
    rx.push(EV_DONE);
    rx.push(status);
    rx.push(D);
}

@entry
program main {
    SDA.release();
    SCL.release();

request:
    B = tx.pull();  // blocks with the bus released until a request arrives
    D = 0;
    if (B == 0) {
        rx.push(EV_DONE);
        rx.push(BAD_SEGMENT_COUNT);
        rx.push(D);
        continue request;
    }

    // Require a stable idle bus: every fresh frame must show both lines high.
    X = F_BUS_FREE;
    do {
        if ((==== SCL) == LOW) { X = F_BUS_FREE; continue; }
        if (SDA.read() == LOW) { X = F_BUS_FREE; continue; }
        X--;
    } while (X != 0);

    SDA.drive_low();
    wait_frames(F_START_HOLD);
    SCL.drive_low();

segment:
    A = tx.pull();
    C = tx.pull();
    send_byte_open_drain(A);
    clock_target_ack();
    if (TMP == HIGH) {
        stop_condition();
        abort_and_drain(NACK_ADDRESS, A.bit(0) == WRITE);
        continue request;
    }

    if (A.bit(0) == WRITE) {
        while (C != 0) {
            OSR = tx.pull();
            C--;
            send_byte_open_drain(OSR);
            clock_target_ack();
            if (TMP == HIGH) {
                stop_condition();
                abort_and_drain(NACK_DATA, true);
                continue request;
            }
            D++;
        }
    } else {
        while (C != 0) {
            C--;  // zero means this is the final byte in the segment
            read_bits_open_drain(SDA, 8, into ISR);
            rx.push(EV_DATA);
            rx.push(ISR);  // may block safely: SCL is low before the ACK bit
            D++;
            clock_master_ack(C != 0);
        }
    }

    B--;
    if (B != 0) {
        start_or_repeated_start();
        continue segment;
    }

    stop_condition();
    rx.push(EV_DONE);
    rx.push(OK);
    rx.push(D);
    continue request;
}
```

A compiler would lower `send_byte_open_drain`, `clock_target_ack`, pin methods,
queue operations, `====`, `wait_frames`, and structured loops to PE16
instructions: loads/stores and ALU operations for variables, shifts, and bit
tests; MMIO poll loops for waits/FIFOs; and labels/`Bcc`/`JMP` for control
flow. The C-like syntax adds readability, not a hardware call stack, hidden
buffering, or protocol-specific opcodes. The IO Peripheral's frame buffer is
the only input buffer; its depth and latest-frame/overflow policy are RTL
decisions, but the program above relies only on the single-frame contract
stated earlier.

An initial compiler can be a deliberately small source-to-machine-code
translator organized as explicit passes: parse declarations, expressions,
`if`/`while`/`do`/`repeat`/labels, and inline macros; desugar and expand macros;
compute control flow; select PE16 instructions (including synthesized bit/shift
and MMIO poll sequences); allocate registers with spills to data memory as
needed; patch operand/branch range constraints; then emit PE16 words and a
listing. The compiler should report register allocation, spill slot count, data
memory use, and a per-block static cycle estimate. Because PE16 does not execute
a wait instruction, frame-wait loops are small polling loops and the compiler
can report their cost; a hard fatal error should be reserved for statically
proven violations of the configured frame budget rather than assuming every
source loop is frame-timed.

## Pseudocode

The syntax below is illustrative pseudocode, not PE16 assembly. PE16 implements
none of `PINSET`, `PINDIRS`, `SAMPLE`, `IN`, `OUT`, `WAIT_*`, `PUSH`, `PULL`,
or `SEND_BYTE` directly; those mnemonics stand for the PE16 lowering described
above (MMIO loads/stores, software poll loops, synthesized mask/shift sequences,
and inline macros). For example, `XOR OSR, 0xFF` in a macro means materialize
`0xFF` in a scratch register then use PE16 `XOR` (there is no immediate XOR),
`BITSET`-style branches mean load a mask, `AND`, and branch on the zero flag,
and `PINSET`/`PINDIRS` mean MMIO stores. `JMP PIN SDA, label` in the following
paragraph is shorthand for reading the buffered input MMIO byte and branching
on its bit; PE16 has no pin-conditioned branch opcode. The compiler emits only
encodings defined in `docs/instruction_set.md`.

```text
const SDA = pin_inout_0
const SCL = pin_inout_1

const EV_DATA = 0xD0
const EV_DONE = 0xD1
const OK = 0
const NACK_ADDRESS = 1
const NACK_DATA = 2
const BAD_SEGMENT_COUNT = 3

# 100 kHz timing at a 50 MHz engine clock with a 50-cycle (1 us) IO frame.
# The divider is configured to FRAME_CYCLES before the program starts.
const FRAME_CYCLES = 50
const F_LOW = 5
const F_HIGH = 5        # 5+ frames high after fresh-frame observation
const F_SAMPLE = 3
const F_HIGH_TAIL = 2
const F_START_HOLD = 5
const F_STOP_SETUP = 5  # 5+ frames setup after fresh-frame observation
const F_BUS_FREE = 5

program:
    MOVI A, 0
    MOVI B, 0
    MOVI C, 0
    MOVI D, 0
    PINSET SDA, 0
    PINSET SCL, 0
    PINDIRS SDA, 0       # release both open-drain lines
    PINDIRS SCL, 0

next_request:
    PULL B               # blocks here until a request begins
    MOVI D, 0
    JZ B, bad_segment_count

# Require F_BUS_FREE consecutive fresh frames with both lines high.
wait_bus_free:
    MOVI X, F_BUS_FREE
wait_free_frame:
    WAIT_NEW
    SAMPLE TMP, SCL
    JZ TMP, reset_free_count
    SAMPLE TMP, SDA
    JZ TMP, reset_free_count
    DECJNZ X, wait_free_frame
    JMP bus_free
reset_free_count:
    MOVI X, F_BUS_FREE
    JMP wait_free_frame
bus_free:
    PINDIRS SDA, 1       # START: SDA falls while SCL is high
    WAIT_FRAMES F_START_HOLD
    PINDIRS SCL, 1       # pull SCL low

next_segment:
    PULL A               # addr_rw
    PULL C               # bytes remaining in this segment
    MOV OSR, A
    SEND_BYTE            # address and R/W bit
    ACK_SLOT             # leaves SCL low; TMP=0 for ACK, nonzero for NACK
    JNZ TMP, nack_address

    JMP BITSET A, 0, read_segment

write_segment:
    JZ C, segment_done
write_byte:
    PULL OSR             # blocks only with SCL low, between bytes
    DEC C                # after this byte, C is queued bytes still to drain
    SEND_BYTE
    ACK_SLOT
    JNZ TMP, nack_data
    INC D
    JNZ C, write_byte
    JMP segment_done

read_segment:
    JZ C, segment_done
read_byte:
    DEC C                # zero after this is the final byte of this segment
    MOVI X, 8
    MOVI ISR, 0
read_bit:
    PINDIRS SCL, 1       # low phase begins; SDA remains released
    WAIT_FRAMES F_LOW
    PINDIRS SCL, 0       # release SCL; target may stretch it low
    WAIT_PIN SCL, 1      # fresh frame must show SCL high
    WAIT_FRAMES F_SAMPLE # move into the high phase; frame stays current
    IN ISR, SDA, 1       # shifts buffered SDA sample from this fresh frame
    WAIT_FRAMES F_HIGH_TAIL
    PINDIRS SCL, 1
    DECJNZ X, read_bit

    PUSHI EV_DATA        # may block with SCL low; sampling continues meanwhile
    PUSH ISR
    INC D
    JZ C, read_last
    MASTER_ACK           # pull SDA low for ACK, clock ninth bit, release SDA
    JMP read_byte
read_last:
    MASTER_NACK          # leave SDA released for NACK, then clock ninth bit
    JMP segment_done

segment_done:
    DEC B
    JZ B, request_ok
    REPEATED_START
    JMP next_segment

request_ok:
    STOP
    EMIT_DONE OK, D
    JMP next_request

nack_address:
    STOP
    JMP BITSET A, 0, addr_nack_read
    DRAIN C               # address NACK: discard this write segment's payload
addr_nack_read:
    DRAIN_LATER_SEGMENTS
    EMIT_DONE NACK_ADDRESS, D
    JMP next_request

nack_data:
    STOP
    DRAIN C               # current byte was consumed; C is the unconsumed tail
    DRAIN_LATER_SEGMENTS
    EMIT_DONE NACK_DATA, D
    JMP next_request

bad_segment_count:
    EMIT_DONE BAD_SEGMENT_COUNT, D
    JMP next_request
```

The following macros are inline code templates. Every path that releases SCL
uses `WAIT_PIN`/fresh-frame waits, so a stretching target extends the high
phase and an old pre-release sample cannot be mistaken for a high level. The
high/low counts are measured from fresh-frame observations and include that
one-frame detection granularity.

```text
macro SEND_BYTE:
    XOR OSR, 0xFF         # map data 0 to drive-low, data 1 to release
    MOVI X, 8
send_bit:
    OUT PINDIRS, OSR, 1   # 1 drives the low output latch; 0 releases SDA
    WAIT_FRAMES F_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1       # fresh frame observes rise / clock stretching
    WAIT_FRAMES F_HIGH
    PINDIRS SCL, 1
    DECJNZ X, send_bit
    PINDIRS SDA, 0        # release SDA for the target's ACK/NACK

macro ACK_SLOT:
    PINDIRS SDA, 0
    WAIT_FRAMES F_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT_FRAMES F_SAMPLE  # current frame is fresh
    SAMPLE TMP, SDA       # buffered SDA from that frame
    WAIT_FRAMES F_HIGH_TAIL
    PINDIRS SCL, 1

macro MASTER_ACK:
    PINDIRS SDA, 1
    WAIT_FRAMES F_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT_FRAMES F_HIGH
    PINDIRS SCL, 1
    PINDIRS SDA, 0

macro MASTER_NACK:
    PINDIRS SDA, 0
    WAIT_FRAMES F_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT_FRAMES F_HIGH
    PINDIRS SCL, 1

macro REPEATED_START:
    PINDIRS SDA, 0
    WAIT_FRAMES F_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT_FRAMES F_HIGH
    PINDIRS SDA, 1
    WAIT_FRAMES F_START_HOLD
    PINDIRS SCL, 1

macro STOP:
    PINDIRS SCL, 1
    PINDIRS SDA, 1
    WAIT_FRAMES F_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT_FRAMES F_STOP_SETUP
    PINDIRS SDA, 0
    WAIT_FRAMES F_BUS_FREE

macro DRAIN count:
    JZ count, drain_finished
    drain_current:
    PULL OSR
    DEC count
    JNZ count, drain_current
    drain_finished:

macro DRAIN_LATER_SEGMENTS:
    DEC B                 # current segment is already handled
drain_next_segment:
    JZ B, drain_finished
    PULL A
    PULL C
    JMP BITSET A, 0, drain_read_segment
    DRAIN C
drain_read_segment:
    DEC B
    JMP drain_next_segment
drain_finished:

macro EMIT_DONE status, count:
    PUSHI EV_DONE
    PUSHI status
    PUSH count
```

In real assembly, macro-local labels must be uniquely expanded (or use local
label syntax), and `DRAIN count` must receive a register operand. The listing
shows intent and control flow, not a tested assembler dialect.

## Why the waits and queues are placed here

- An empty TX FIFO at `next_request` leaves both lines released: this is how the
  engine waits for the next host send without spinning.
- A missing write byte blocks at a byte boundary with SCL low. There is no
  mid-byte FIFO dependency.
- A full RX FIFO blocks after the eight read bits, while SCL is low and before
  the master ACK/NACK bit. The target cannot send the next byte until the
  program has stored the current one. IO sampling continues during the stall;
  the next critical read is preceded by `wait_frames`/`WAIT_PIN`, so it uses a
  fresh post-stall frame rather than the pre-stall buffered sample.
- Pin input is sampled by the IO Peripheral at every clock-divider frame and
  held for the frame window. There is deliberately no per-edge pin-event FIFO:
  I2C is level-sampled at scheduled points, and the divider rate is chosen so
  that the sample point falls safely inside each high phase. `WAIT_PIN` makes
  SCL clock-stretching and idle-bus checks observe fresh frames.
- The RP2350 being faster than I2C is useful for keeping TX supplied and RX
  drained, but correctness comes from FIFO backpressure and frame-aligned
  sampling, not from assuming the host can recover lost pin transitions or
  that the CPU samples at an exact instruction cycle.

The host SPI clock and engine clock may be unrelated. If they are separate
clock domains in RTL, the host FIFOs must be safe across that boundary; this
document assumes that FIFO contract and does not specify its implementation.
The IO divider is derived from the engine clock and sets the frame window for
both pin sampling and frame waits.

## Deliberate first-version limits

This program supports 7-bit addresses, START/repeated-START/STOP, ACK/NACK,
blocking FIFO flow control, and clock stretching. It omits 10-bit addressing,
multi-master arbitration, bus-stuck recovery, and timeout policy. A timeout
could later use a generic frame/cycle counter and branch, not an `I2C_TIMEOUT`
instruction. The 100 kHz timing constants are illustrative and conservative;
faster modes need shorter `FRAME_CYCLES`, separate cycle-audited constants, and
target-specific rise-time checks.

Sampling resolution is one input frame. Pin transitions between frame ticks
are not captured; a future edge-sensitive protocol would need a faster divider,
an input FIFO with overflow tracking, or a separate edge-capture primitive.
The simple frame-buffer contract here (latest sample valid for its frame
window) is sufficient for I2C and the companion UART example.

The authoritative ISA is PE16 in `docs/instruction_set.md`; its encoding is
already written there and this proposal adds no protocol-specific opcodes. The
remaining hardware work is the memory-mapped IO peripheral (pins, frame tick,
FIFOs, optional timers) and its address map, plus area measurement of the
peripheral. The clock-divider event/flags and frame-buffer address path belong
in that IO Peripheral, not in new CPU instructions.
