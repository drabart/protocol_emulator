# UART Full-Duplex Polling Proposal

This companion example uses the C-like source style proposed in
[`i2c_master.proposal.md`](i2c_master.proposal.md) and targets the PE16 minimal
ISA in [`../docs/instruction_set.md`](../docs/instruction_set.md). It focuses
on asynchronous full-duplex scheduling; the authoritative instruction encoding
and CPU behavior are in `docs/instruction_set.md`.

> **Architecture update (checked against `docs/instruction_set.md`).** PE16 has
> no pin, wait, shift, FIFO, timer, event, or interrupt opcodes. All I/O in this
> proposal is lowered to `LB`/`SB`/`LW`/`SW` accesses to a memory-mapped IO
> peripheral plus ordinary ALU/branch polling loops. The peripheral address map
> is not yet defined by `instruction_set.md` and is a provisional RTL/compiler
> ABI. Data memory is addressable (currently 512x16 = 1 KiB), so state may live
> in registers or data-memory slots/spills; instructions live in 1024x16 words.
> `====` and `wait_event(mask)` are source-level polling loops, not CPU
> instructions or interrupts.

## Scheduling idea

The IO Peripheral shown in the block diagram samples all input-capable pins on
each tick from its clock divider and holds that sample in the input frame
buffer for the whole frame window. The CPU reads the buffered value whenever it
gets to it in the window. In the source language, `====;` waits for the next
input frame and `==== pin` waits for a fresh frame and returns that frame's
sample; both lower to a polling loop on the divider's new-frame flag (MMIO
status read + branch), not a CPU interrupt handler or wait opcode. The I2C
proposal defines this frame model and operator in detail.

A single-threaded engine cannot block waiting for a TX byte or for an RX edge:
while blocked on either, it would stop servicing the other direction. Instead,
the program sets the divider to the UART oversampling period and runs one pass
per input frame:

- The hardware captures RX at the frame tick, independent of how long the CPU
  takes to reach the RX code in that frame.
- The loop waits for the next frame with `====;` at its top, so a pass that
  finishes early polls until the next tick. Unlike the earlier `@periodic`
  sketch, an `if`/`else` path does not need compiler-inserted wait padding to
  the exact period: every path ends at the same `====;` frame boundary. Because
  `====;` is a software poll loop on PE16, the compiler should report the
  worst-case path length and flag any loop body that statically cannot finish
  before the next frame tick; a late pass skips an oversample frame.
- TX and RX each keep their own small state and frame countdown in source
  variables (allocated to PE16 registers or data-memory slots). The pass
  services both directions, so an active receive does not suspend transmission,
  and an active transmission does not suspend start-bit detection. There is no
  runtime task switch, call stack, or per-byte software queue beyond the host
  FIFOs and the TX/RX shift state.

Both FIFO operations in this example use the nonblocking (`TRY`) form described
in the I2C proposal. On PE16 these are short MMIO status-check/branch/data
sequences, not a single FIFO opcode. An empty TX FIFO leaves TX idle-high and
does not delay RX polling. A full RX FIFO drops the new byte, sets a sticky
overrun flag, and continues polling; blocking on RX storage could miss the next
start bit. The RP2350 should drain RX promptly, but correctness must not depend
on it doing so before every arriving byte.

The TX service is placed before the variable-length RX service in the loop so
all TX pin writes happen near the frame boundary, before RX branch work can
delay them. If the IO Peripheral commits queued output writes on the frame
tick, TX edge placement is even more deterministic; otherwise the fixed
output-write latency and the small instruction-path offset are part of the
timing budget.

This shared-frame version is the low-area baseline. It couples TX and RX to
one frame grid, quantizes baud to `OVERSAMPLE * FRAME_CYCLES`, and asks the CPU
to execute a combined service pass every 16x frame (about 27 cycles at 50 MHz /
115200 baud). A proposed generic timer/event extension, described after the
baseline pseudocode, gives each direction its own phase and lets the CPU service
bit events instead of oversample ticks.

## UART host queue format

The generic host TX/RX FIFOs are raw byte streams; there is no header, address,
length field, or per-request status event like the I2C example's. For this
8N1 program:

- Each byte written to the TX FIFO becomes one 8N1 UART frame (start bit,
  8 data bits LSB-first, stop bit). There is no `addr_rw` or segment length.
- Each received 8N1 frame with a valid stop bit pushes one raw data byte into
  the RX FIFO.
- Receive drops and framing errors are recorded in the engine's sticky status
  flags (`rx_overrun`, `rx_framing_error`) rather than inserted into the RX byte
  stream. If a protocol-level event stream is wanted, the program and host
  library can define one on top of the same generic FIFOs.

The I2C proposal's segment format is application-specific framing for that
program, not a shared hardware FIFO format.

## Pseudocode

Illustrative 8N1 UART, LSB-first, with compile-time-selected baud and pins. At
50 MHz and 115200 baud, one bit is about 434 engine cycles. This example uses a
16x oversample: a 27-cycle IO frame gives 16 frames per bit = 432 cycles/bit
(115740.7 baud, about +0.47% from 115200), which is within normal UART baud
tolerance. A fractional divider or a different `OVERSAMPLE` can reduce the
error if needed. The IO clock divider is programmed to `FRAME_CYCLES` before
execution by host/build metadata or an MMIO initialization sequence agreed with
the RTL; this is not a PE16 instruction. Because `====;` is a software poll loop
and PE16 has no shifts, the loop's cycle count has to be checked/reported
against the frame budget.

```c
// Source style follows the I2C proposal. `====;` is a poll loop over the
// memory-mapped frame flag, not a PE16 wait opcode.
const u16 CLOCK_HZ = 50_000_000;
const u32 BAUD = 115_200;
const u16 OVERSAMPLE = 16;
const u16 FRAME_CYCLES = 27;    // IO clock divider; 16 * 27 = 432 cycles/bit

const u8 BIT_FRAMES = OVERSAMPLE;        // 16
const u8 HALF_BIT_FRAMES = OVERSAMPLE / 2; // 8

pin<digital_out> TX = pin_out(0);
pin<digital_in> RX = pin_in(0);  // sampled by IO peripheral every frame
fifo<u8> tx_fifo;                 // host -> engine
fifo<u8> rx_fifo;                 // engine -> host

// Persistent state is allocated by the compiler to PE16 registers or
// data-memory slots; there is no per-call stack frame.
enum TxState { TX_IDLE, TX_START, TX_DATA, TX_STOP };
enum RxState { RX_IDLE, RX_START_CHECK, RX_DATA, RX_STOP_CHECK };
reg<TxState> tx_state = TX_IDLE;
reg<RxState> rx_state = RX_IDLE;
reg<u8> tx_shift;
reg<u8> rx_shift;
reg<u4> tx_bit;
reg<u4> rx_bit;
counter<u5> tx_remaining;         // 0..16 frames, not 0..434 cycles
counter<u5> rx_remaining;
reg<bool> rx_overrun = false;
reg<bool> rx_framing_error = false;

inline macro start_tx_if_ready() {
    if (tx_state == TX_IDLE) {
        u8 next_byte;
        if (tx_fifo.try_pop(into next_byte)) {
            tx_shift = next_byte;
            tx_bit = 0;
            TX.write(LOW);                 // start bit
            tx_remaining = BIT_FRAMES;
            tx_state = TX_START;
        }
    }
}

inline macro service_tx() {
    if (tx_state != TX_IDLE) {
        if (tx_remaining > 1) {
            tx_remaining--;
        } else {
            // One bit period of frame ticks has elapsed.
            tx_remaining = BIT_FRAMES;
            if (tx_state == TX_START) {
                TX.write(tx_shift.bit(0));
                tx_bit = 1;
                tx_state = TX_DATA;
            } else if (tx_state == TX_DATA && tx_bit < 8) {
                TX.write(tx_shift.bit(tx_bit));
                tx_bit++;
            } else if (tx_state == TX_DATA) {
                TX.write(HIGH);            // stop bit
                tx_state = TX_STOP;
            } else {
                tx_state = TX_IDLE;        // stop bit completed
            }
        }
    }
}

inline macro service_rx() {
    if (rx_state == RX_IDLE) {
        if (RX.read() == LOW) {
            // Candidate start from this frame's buffered RX sample.
            // Validate at its midpoint to reject short glitches.
            rx_remaining = HALF_BIT_FRAMES;
            rx_state = RX_START_CHECK;
        }
    } else if (rx_remaining > 1) {
        rx_remaining--;
    } else {
        // Sample boundary: RX.read() is the frame captured at this tick.
        rx_remaining = BIT_FRAMES;
        if (rx_state == RX_START_CHECK) {
            if (RX.read() == LOW) {
                rx_shift = 0;
                rx_bit = 0;
                rx_state = RX_DATA;
            } else {
                rx_state = RX_IDLE;
            }
        } else if (rx_state == RX_DATA) {
            rx_shift.set_bit(rx_bit, RX.read());
            rx_bit++;
            if (rx_bit == 8) rx_state = RX_STOP_CHECK;
        } else {                           // sample stop-bit center
            if (RX.read() == HIGH) {
                if (!rx_fifo.try_push(rx_shift)) rx_overrun = true;
            } else {
                rx_framing_error = true;
            }
            rx_state = RX_IDLE;
        }
    }
}

@entry
program uart_duplex {
    TX.write(HIGH);                    // UART idle mark

    loop {
        ====;                          // wait for next IO input frame tick
        service_tx();                  // deterministic TX writes before RX work
        start_tx_if_ready();           // PULL.TRY; idle TX remains high
        service_rx();                  // reads buffered RX from this frame
    }
}
```

No `@periodic(POLL_CYCLES)` padding is needed in this version: the IO divider
supplies the frame period and `====;` (a software poll loop on PE16) aligns every
pass to the frame boundary. On PE16 the polling loop itself and the pass body
consume instructions from the frame budget; the timestamp of the RX sample is
still the frame tick, not the moment the CPU reaches `service_rx()`, so
variable TX work earlier in the pass does not shift the RX sample point. The
per-frame countdowns are integer numbers of frames; the residual baud error is
set by the divider configuration (`432` cycles per bit above). If the divider
supports fractional or remainder-carrying division, it can be programmed to the
nominal 434 cycles/bit; otherwise choose a divider value or oversample ratio
that fits the baud tolerance.

## Limits of the shared frame tick

The baseline above keeps both directions in one program and one frame grid. It
has several limitations that matter for a general full-duplex UART:

- **CPU service rate:** at 115200 baud a 16x frame is about 27 cycles. A
  combined TX+RX service pass is unlikely to fit in 27 cycles on a small engine.
  Two independent dividers that still generate 16x events do not reduce this
  load at all.
- **Shared phase and rounding:** TX starts on a frame boundary and RX phase is
  quantized to the same grid. The integer `FRAME_CYCLES` choice sets the baud
  error for both directions together (432 versus nominal 434 cycles/bit).
- **RX start alignment:** a falling edge between frames waits for the next
  global tick before the start-bit count begins, adding up to one frame of
  phase error. There is no hardware edge-triggered start capture.
- **TX edge timing:** the CPU must respond to a frame tick and write the output
  bit; if the other direction's work takes variable time first, TX edges jitter.

## Proposed extension: independent TX/RX timers

Two independently started dividers are part of the answer, but not the whole
answer. They solve phase/baud coupling if each direction has its own start
trigger and reload. Full duplex on one CPU still needs latched event flags and
deterministic arbitration, RX start-edge qualification/re-arming, capture of
the pin value at the event instant, and a way to wake for TX FIFO data without
polling. For high baud rates or jitter-free TX, the timer should also be able
to clock a generic shift/bit-count path or commit a preloaded output bit on the
timer event so the CPU is not in the bit-edge critical path.

The generic IO Peripheral extension proposed in the I2C document would provide
timer/event channels with:

- programmable period and first-compare delay (optionally fractional for exact
  baud),
- a trigger selectable between software start and a selected pin edge,
- a latched pending flag, an optional capture value for selected input pins,
  and an optional output-latch update on the event,
- explicit re-arm and overrun/missed-event status,
- MMIO event flags for timer, input-frame, and FIFO state that a
  `wait_event(mask)` source loop polls; no CPU interrupt handler or hardware
  stack is needed.

This extension is **not** part of `docs/instruction_set.md` and is not
implemented by the minimal PE16 core. It would be an MMIO peripheral contract:
timer configuration/capture/ack operations would be `LB`/`SB`/`LW`/`SW`
sequences, and `wait_event(mask)` would be a polling loop with `Bcc`. The
shared-frame version above is the baseline that needs no additional timer
hardware; the timer-extension version is a future option once the peripheral
register map exists.

The RX channel is armed on a falling edge of RX, ignores further edges until
re-armed, fires first at half a bit to validate the start bit, then every full
bit and captures RX in the channel's capture register. The TX channel is
started by software when the start bit is written and fires at each bit
boundary. Each channel uses the same engine clock but has its own phase and
reload, so the 27-cycle 16x loop is replaced by approximately one event per bit
per direction (about 434 cycles at 115200 baud). A 434-cycle reload already
gives 115207 baud (about +0.006% versus 115200); a fractional reload can hit
the nominal rate more closely.

This can be implemented as two full programmable timer channels, or reduced to
one shared base tick plus two independent per-direction phase counters when TX
and RX use the same baud rate. Both are generic timing primitives, not UART
instructions; the program still implements the framing state machine.

```c
// Illustrative source style. Timer objects and wait_event() below are an
// optional MMIO peripheral contract, not PE16 instructions; on PE16 all timer
// registers are accessed with LB/SB/LW/SW and wait_event() is a polling loop.
const u16 BIT_CYCLES = 434;       // or fractional 434.027 with a fractional timer
const u16 HALF_BIT_CYCLES = 217;

pin<digital_out> TX = pin_out(0);
pin<digital_in> RX = pin_in(0);
fifo<u8> tx_fifo;
fifo<u8> rx_fifo;

// Generic IO Peripheral timer channels.
timer rx_timer;
timer tx_timer;

const u8 EV_RX = 1 << 0;          // RX timer event
const u8 EV_TX = 1 << 1;          // TX timer event
const u8 EV_TX_FIFO = 1 << 2;     // generic TX FIFO nonempty/wakeup event

enum TxState { TX_IDLE, TX_START, TX_DATA, TX_STOP };
enum RxState { RX_START_CHECK, RX_DATA, RX_STOP_CHECK };
reg<TxState> tx_state = TX_IDLE;
reg<RxState> rx_state = RX_START_CHECK;
reg<u8> tx_shift;
reg<u8> rx_shift;
reg<u4> tx_bit;
reg<u4> rx_bit;
reg<bool> rx_overrun = false;
reg<bool> rx_framing_error = false;

inline macro arm_rx() {
    rx_timer.stop();
    rx_timer.arm();                // next falling edge of RX starts the sequence
    rx_state = RX_START_CHECK;
}

inline macro start_tx_if_ready() {
    if (tx_state == TX_IDLE) {
        u8 next_byte;
        if (tx_fifo.try_pop(into next_byte)) {
            tx_shift = next_byte;
            tx_bit = 0;
            TX.write(LOW);         // start bit
            tx_state = TX_START;
            tx_timer.start();      // start phase-accumulating bit timer
        }
    }
}

inline macro service_tx() {
    // Called on each TX timer event; the event is one bit time after the
    // previous output transition.
    if (tx_state == TX_START) {
        TX.write(tx_shift.bit(0));
        tx_bit = 1;
        tx_state = TX_DATA;
    } else if (tx_state == TX_DATA && tx_bit < 8) {
        TX.write(tx_shift.bit(tx_bit));
        tx_bit++;
    } else if (tx_state == TX_DATA) {
        TX.write(HIGH);            // stop bit
        tx_state = TX_STOP;
    } else if (tx_state == TX_STOP) {
        tx_state = TX_IDLE;        // stop bit complete
        tx_timer.stop();
    }
}

inline macro service_rx() {
    // rx_timer.capture is the RX level latched at the event instant, not the
    // current pin level, so CPU latency after the event does not move the sample.
    bool sample = rx_timer.capture;
    if (rx_state == RX_START_CHECK) {
        if (sample == LOW) {
            rx_shift = 0;
            rx_bit = 0;
            rx_state = RX_DATA;
        } else {
            arm_rx();              // short glitch: reject and wait for next edge
        }
    } else if (rx_state == RX_DATA) {
        rx_shift.set_bit(rx_bit, sample);
        rx_bit++;
        if (rx_bit == 8) rx_state = RX_STOP_CHECK;
    } else if (rx_state == RX_STOP_CHECK) {
        if (sample == HIGH) {
            if (!rx_fifo.try_push(rx_shift)) rx_overrun = true;
        } else {
            rx_framing_error = true;
        }
        arm_rx();                  // re-arm in stop-bit center for next start
    }
}

@entry
program uart_duplex_timers {
    TX.write(HIGH);                // UART idle mark

    rx_timer.period = BIT_CYCLES;
    rx_timer.first = HALF_BIT_CYCLES;
    rx_timer.trigger = EDGE_FALLING(RX);
    rx_timer.capture = RX;
    rx_timer.one_shot_trigger = true;

    tx_timer.period = BIT_CYCLES;
    tx_timer.trigger = SOFTWARE;

    arm_rx();                      // RX timer waits for the first falling edge

    loop {
        // Only listen for FIFO data while TX is idle; while transmitting,
        // wait for TX bit events and RX events.
        u8 mask = EV_RX | ((tx_state == TX_IDLE) ? EV_TX_FIFO : EV_TX);
        u8 ev = wait_event(mask);

        // TX first so its pin write is not delayed by variable-length RX work.
        // If both events are pending, TX event is handled first; the RX capture
        // register holds its sample until service_rx() runs.
        if (ev & EV_TX) {
            service_tx();
            tx_timer.ack();
        }
        if (ev & EV_RX) {
            service_rx();
            rx_timer.ack();
        }
        start_tx_if_ready();      // start next byte immediately after stop bit
    }
}
```

In this version `EV_TX_FIFO` is a generic FIFO-notempty/edge flag from the IO
Peripheral so the CPU can sleep when both timers are idle instead of polling
the host FIFO. If a timer produces another event before the CPU acknowledges
the previous one, the channel's missed-event flag is set. For very high baud
rates or strict TX edge placement, the same channels can clock a generic shift
register and bit counter (or commit a preloaded bit from a shadow register on
the timer event), reducing the CPU to byte-level FIFO service; that is still a
generic serial primitive usable by SPI and other protocols.

## Constraints this exposes

- `try_pop` and `try_push` are source-level nonblocking operations lowered to
  MMIO status-check/branch/data sequences (`LB`/`SB`/`LW`/`SW`), not a TRY mode
  of a FIFO opcode. The status test and data access must be specified as atomic
  at the peripheral ABI level: with a single engine consumer for TX and single
  engine producer for RX, checking status before accessing data is safe because
  the host only adds to TX and drains RX. With separate host-SPI and engine
  clocks, the FIFOs need a safe clock-domain crossing.
- `====` is the source-level frame synchronization operator: it waits for the
  clock divider's new input-frame flag and then reads the buffered pin. On PE16
  it compiles to an MMIO status poll loop (`LB` + `Bcc`) plus an ordinary
  buffered-input read, not a `WAIT.NEW`/`PIN` opcode and not an asynchronous CPU
  interrupt. `@periodic` remains an optional deferred annotation; PE16 has no
  `WAIT` instruction, so padding would be a calibrated delay loop. UART relies
  on the IO frame tick instead. The compiler should report worst-case path
  cycles and reject a loop body when it can statically prove the body exceeds
  `FRAME_CYCLES`, since an overrun skips an oversample frame.
- TX and RX have independent countdown state, held in two ordinary source
  variables allocated to PE16 registers or data-memory slots. Because they count
  frames at 16x oversampling, each needs only 5 bits (values 0..16) rather than
  the 9-bit engine-cycle counters in the earlier cycle-counted version. PE16 has
  no hardware counter instructions; increments/decrements/comparisons use
  `ADDI`/`CMP`/`Bcc`. Their area and register/memory pressure must still be
  included in synthesis estimates, and their width must grow if a larger
  oversample ratio or a much lower baud with the same frame divider is selected.
- The supported baud is bounded by the compiled worst-case cycles per pass
  (which must fit in one divider frame), the divider resolution/error, input
  synchronizer latency, and the oversampling ratio. Simulation must check both
  directions at the intended baud and with back-to-back bytes, including the
  divider's actual rounded frame period.
- RX pin changes are buffered by the IO Peripheral only at frame ticks, not
  continuously captured. Polling observes the latched level for each frame, so
  CPU instruction timing no longer matters, but sampling resolution is still
  one frame and changes between ticks are not seen. It is not a general
  edge-capture mechanism for faster protocols; that would need a faster divider,
  an input FIFO, or a dedicated edge-capture primitive.
- The IO frame buffer contract is "latest sample valid for the whole frame
  window." The programs assume the CPU drains/reads at least once per frame
  when frame-by-frame behavior matters; a missed frame should raise a sticky
  overrun/missed-frame status, and the divider must be configured before the
  program starts. If the RTL implements a multi-entry input FIFO, its depth,
  overflow policy, and whether `====` waits for the next sample or pops the
  oldest queued sample must be defined; these examples only need the
  single-frame sample-and-hold behavior.
- FIFO overflow and malformed stop bits are reported through sticky status;
  the engine keeps polling instead of blocking or silently desynchronizing.
- The timer-extension version needs pending/ack/overrun semantics for each
  event source and deterministic priority when TX and RX events coincide. TX is
  serviced first; the RX event captures RX at the event instant, so servicing
  RX after TX work still uses the correct bit value. The CPU must clear/ack
  each event before the next event from that channel or the missed-event flag
  is raised.
- A falling-edge trigger on RX must be gated/re-armed explicitly so data edges
  within a frame cannot restart the bit timer. Start-bit midpoint validation
  rejects short glitches; framing errors re-arm only after the line is high or
  the next valid falling edge. These are generic edge-trigger/capture rules,
  not UART-specific hardware instructions.
- When the CPU writes the next TX bit on a timer event, its service latency
  appears on the pin edge unless the event path is prioritized or the timer
  commits a preloaded output bit in hardware. At 115200 baud the bit-period
  deadline is large; for higher baud, use the generic shift/bit-count or
  shadow-output option. Two triggered dividers alone without these event and
  capture facilities do not solve the full-duplex scheduling problem.
- The timer extension costs two counters/comparators, trigger muxes, and event
  state; area must be measured. It is an optional MMIO peripheral extension, not
  part of the minimal PE16 ISA. If it is not implemented in the first RTL
  revision, the shared-frame baseline remains the lower-area fallback, with its
  tighter 16x-loop and coupled-timing constraints.
