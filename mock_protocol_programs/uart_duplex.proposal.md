# UART Full-Duplex Polling Proposal

This companion example uses the C-like source style proposed in
[`i2c_master.proposal.md`](i2c_master.proposal.md). It focuses on asynchronous
full-duplex scheduling; ISA and instruction encoding remain in the I2C proposal.

## Scheduling idea

A single-threaded engine cannot block waiting for a TX byte or for an RX edge:
while blocked on either, it would stop servicing the other direction. Instead,
it runs a statically scheduled periodic loop. Each pass checks the TX FIFO
without waiting, samples the synchronized RX pin, and advances the TX and RX
state machines if their countdown reaches a bit-time boundary. The compiler
pads each control-flow path with the existing cycle-wait operation so the pass
has a fixed period; it rejects the program if its longest path exceeds that
period.

TX and RX each keep their own small state and deadline in registers. The pass
services both directions, so an active receive does not suspend transmission,
and an active transmission does not suspend start-bit detection. There is no
runtime task switch, call stack, or per-byte software queue beyond the host
FIFOs and the TX/RX shift state.

Both FIFO operations in this example use the generic FIFO opcode family's
atomic `TRY` mode, defined in the I2C proposal. An empty TX FIFO leaves TX
idle-high and does not delay RX polling. A full RX FIFO drops the new byte, sets
a sticky overrun flag, and continues polling; blocking on RX storage could miss
the next start bit. The RP2350 should drain RX promptly, but correctness must
not depend on it doing so before every arriving byte.

## Pseudocode

Illustrative 8N1 UART, LSB-first, with compile-time-selected baud and pins. At
50 MHz and 115200 baud, one bit is about 434 engine cycles. This example polls
16 times per bit (about 27 cycles per slot). The compiler pads each path to
exactly `POLL_CYCLES`, using cycle waits, and rejects it if any path is too
long. Higher oversampling may be selected when the compiled loop fits; the
chosen rate must be verified against synchronizer latency and baud tolerance.

```c
const u32 CLOCK_HZ = 50_000_000;
const u32 BAUD = 115_200;
const u16 BIT_CYCLES = round(CLOCK_HZ / BAUD);  // 434 cycles
const u16 OVERSAMPLE = 16;
const u16 POLL_CYCLES = BIT_CYCLES / OVERSAMPLE; // 27 cycles

pin<digital_out> TX = pin_out(0);
pin<digital_in> RX = pin_in(0);  // synchronized input
fifo<u8> tx_fifo;                 // host -> engine
fifo<u8> rx_fifo;                 // engine -> host

// Persistent state is register allocated; none of these are stack locals.
enum TxState { TX_IDLE, TX_START, TX_DATA, TX_STOP };
enum RxState { RX_IDLE, RX_START_CHECK, RX_DATA, RX_STOP_CHECK };
reg<TxState> tx_state = TX_IDLE;
reg<RxState> rx_state = RX_IDLE;
reg<u8> tx_shift;
reg<u8> rx_shift;
reg<u4> tx_bit;
reg<u4> rx_bit;
counter<u9> tx_remaining;
counter<u9> rx_remaining;
reg<bool> rx_overrun = false;
reg<bool> rx_framing_error = false;

inline macro start_tx_if_ready() {
    if (tx_state == TX_IDLE) {
        u8 next_byte;
        if (tx_fifo.try_pop(into next_byte)) {
            tx_shift = next_byte;
            tx_bit = 0;
            TX.write(LOW);                 // start bit
            tx_remaining = BIT_CYCLES;
            tx_state = TX_START;
        }
    }
}

inline macro service_tx() {
    if (tx_state != TX_IDLE) {
        if (tx_remaining > POLL_CYCLES) {
            tx_remaining -= POLL_CYCLES;
        } else {
            // Carry deadline quantization error forward rather than accumulate it.
            tx_remaining += BIT_CYCLES - POLL_CYCLES;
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
            // Candidate start. Validate at its midpoint to reject short glitches.
            rx_remaining = BIT_CYCLES / 2;
            rx_state = RX_START_CHECK;
        }
    } else if (rx_remaining > POLL_CYCLES) {
        rx_remaining -= POLL_CYCLES;
    } else {
        // Keep the residual so polling quantization does not drift each bit.
        rx_remaining += BIT_CYCLES - POLL_CYCLES;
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
    TX.write(HIGH);                        // UART idle mark

    @periodic(POLL_CYCLES) loop {
        service_rx();                     // never waits on pin or FIFO
        service_tx();                     // uses independent TX countdown
        start_tx_if_ready();              // PULL.TRY; idle TX remains high
    }
}
```

## Constraints this exposes

- `try_pop` and `try_push` compile to the `TRY` mode of the same FIFO opcode
    family used in blocking mode by I2C. The operation and success flag update
    are atomic. With separate host-SPI and engine clocks, the FIFOs need a safe
    clock-domain crossing.
- `@periodic(POLL_CYCLES)` is a compile-time scheduling annotation, not an
    opcode. The compiler cycle-counts each path, emits `WAIT` padding to make the
    period fixed, and rejects any path exceeding the period. No free-running
    timer read or `cycles()` instruction is assumed.
- TX and RX have independent countdown state, allocated to two generic
    counter/register values. At 115200 baud and 50 MHz, each needs to represent
    at least 434 cycles (9 bits); their width must grow for lower baud rates.
    Their area and register pressure must be included in synthesis estimates.
- The supported baud is bounded by the compiled worst-case cycles per pass,
    input synchronizer latency, oversampling ratio, and TX/RX bit-period error.
    Simulation must check both directions at the intended baud and with
    back-to-back bytes.
- RX pin changes are not queued. Polling observes the synchronized level at
  bounded intervals; this works only while the loop meets its timing budget.
  It is not a general edge-capture mechanism for faster protocols.
- FIFO overflow and malformed stop bits are reported through sticky status;
  the engine keeps polling instead of blocking or silently desynchronizing.
