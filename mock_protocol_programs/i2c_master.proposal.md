# I2C Master: Pseudocode and ISA Proposal

This is a concrete design proposal for the programmable pin engine, not a
committed ISA or RTL specification. The ASIC remains a general pin processor;
I2C behavior is entirely in this program.

## Project fit

The project goal is a small, reprogrammable, cycle-timed pin engine. The RP2350
uses the fixed SPI host link to load programs and queue payload; the engine runs
one program at a time and implements the emulated protocol. A small PIO-like
engine with registers, shifters, pin control, waits, branches, and FIFOs fits
that goal better than a general CPU with a stack and data memory.

This example uses no call stack and no transaction-sized buffer. Labels and
branches provide control flow; assembler macros expand inline and do not call
subroutines. The only variable data storage is a few working registers and the
host TX/RX FIFOs.

## Proposed host queue format

TX is a byte stream. One request contains a segment count followed by that many
segments:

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

The RX FIFO is also a byte stream with tagged events:

```text
EV_DATA, byte               # emitted once for each received I2C byte
EV_DONE, status, bytes_done # one terminal event per request
```

`status` is `OK`, `NACK_ADDRESS`, `NACK_DATA`, or `BAD_SEGMENT_COUNT`.
`bytes_done` counts read bytes received or write bytes acknowledged. The event
tags make early NACKs parseable without buffering all read data until the end.
The RP2350 drains these events over SPI.

`PULL.BLOCK reg` stalls when TX is empty; `PUSH.BLOCK reg` stalls when RX is
full. A missing next write byte can therefore pause the bus between bytes with
SCL held low; the program never pauses halfway through a clocked byte. The host
may stream a frame, but should queue it promptly because some targets impose
transaction timeouts. Enqueuing the complete request before its first START is
the simplest host policy.

Pin inputs have no event queue. They are sampled only when the program executes
`SAMPLE`, `IN`, a pin-conditioned branch, or a pin wait. The design must use
synchronized pin inputs and account for their fixed latency. The fast RP2350
does not compensate for missed pin transitions; this I2C master instead
generates SCL and samples SDA at scheduled points.

## Minimal candidate ISA

These are instruction families, not a final binary encoding:

| Family | Required behavior |
|---|---|
| `MOV` / `ALU` | Register/immediate moves; bitwise operations, shifts, add, subtract, compare, increment, decrement. |
| `PIN` | Set output latch, set pin direction/output-enable, and sample selected pins. |
| `SHIFT` | Shift selected pin bits into or out of a register; MSB-first mode is needed. |
| `WAIT` | Wait a programmable number of engine cycles, or block until a selected pin reaches a level. |
| `FIFO` | `PULL` from host TX and `PUSH` to host RX, each with blocking and nonblocking modes. |
| `BRANCH` | Unconditional jump, zero/nonzero or bit-test branch, pin-level branch, and decrement-and-branch. |

The program needs a PC, a small scratch register set, input/output shift
registers, and a one-bit pin-sample temporary. Four byte registers are enough
for the values live at once here: `A` (current address/direction), `B` (segments
remaining), `C` (bytes remaining in the segment), and `D` (bytes done). A loop
counter `X` can be a special counter or another scratch register. There is no
`CALL`, `RET`, stack, general RAM, protocol-specific instruction, or event
interrupt in this minimum.

That is the I2C program's working set, not a claim that it is enough for every
program. The UART example needs independent TX and RX countdowns in addition to
its two shift bytes and state; at 50 MHz / 115200 baud each countdown must
represent at least 434 cycles (9 bits). Those can be generic counter registers
or scratch registers operated on by the same ALU. A single shared countdown is
not enough while both directions are active.

`PINDIRS` below means pin output-enable (`1 = drive`, `0 = input/release`).
Both I2C pins have their output latches held low. Thus driving a zero means
enabling the output, and sending/releasing a one means disabling it. The
program never actively drives either line high.

### FIFO operation semantics

The ISA has one generic FIFO operation family with a mode bit, not separate
protocol-specific instructions:

- `PULL.BLOCK dst` waits for TX data, then consumes one byte into `dst`.
- `PUSH.BLOCK src` waits for RX space, then writes one byte.
- `PULL.TRY dst` consumes one byte only if TX is nonempty.
- `PUSH.TRY src` writes one byte only if RX has space.

The `TRY` forms always complete in one engine instruction and set the
`FIFO_OK` condition flag. On failure, they do not consume/write anything, and
`PULL.TRY` leaves `dst` unchanged. The program branches on `FIFO_OK` before
using the result. The producer/consumer FIFO operation itself is atomic, so
there is no separate status-check/pop race. In a compact encoding, `BLOCK` vs
`TRY` is a mode bit on the existing FIFO opcode family; the flag is consumed by
the existing conditional branch. I2C uses the blocking forms; asynchronous
programs can use the `TRY` forms without changing the host SPI interface. For
brevity, bare `PULL` and `PUSH` in the I2C assembly listing mean `BLOCK`.

Assembler conveniences such as `SEND_BYTE`, `ACK_SLOT`, and `DRAIN` are macros
expanded inline. They are not machine instructions and need no return address.
`WAIT` counts engine-clock cycles; timing constants must include instruction
overhead and be checked against the selected clock and I2C mode.

## Proposed C-Style Source Language

The assembly-like listing below is the low-level view. A programmer-facing
language could look more like C while still compiling only to the primitive
operations above. It is not C: types and control flow are deliberately
restricted so the compiler can prove register use and produce deterministic
code.

The proposed rules are:

- `u8` values are allocated to scratch registers, `OSR`/`ISR`, or a temporary;
  there are no pointers, heap objects, arrays, or general load/store memory.
- `if`, `while`, and `continue` lower to branches. Counted loops may lower to a
  decrement-and-branch instruction. Loop bounds are explicit in the program.
- `tx.pull()` / `rx.push(value)` are blocking. `tx.try_pop(into dst)` /
    `rx.try_push(value)` are nonblocking and return success. They compile to the
    same FIFO opcode family in `BLOCK` or `TRY` mode; no scheduler or interrupt is
    implied.
- `@periodic(cycles)` is a compile-time scheduling annotation for a loop. The
    compiler cycle-counts each path, pads shorter paths using `WAIT`, and rejects
    a path whose work exceeds the requested period. It emits ordinary branches
    and waits; it is not a new hardware opcode or a runtime timer. Blocking FIFO
    operations are not allowed in such a loop because their data-dependent stall
    would violate the period.
- `pin.drive_low()`, `pin.release()`, and `pin.read()` are generic pin
  operations. For an open-drain pin, `release()` switches to input; it never
  drives a logic high.
- `inline macro` bodies are expanded at compile time. They cannot recurse,
  allocate persistent locals, or return at runtime. There is no call stack.
- Locals may only live across operations if the register allocator can assign
  them to the small physical register set. Otherwise compilation fails instead
  of silently spilling to RAM.

Here is the same transaction flow in the proposed source style. `OSR`, `ISR`,
`TMP`, and `X` are explicit engine resources; the compiler must not hide them.

```c
const u16 T_LOW = 250;
const u16 T_HIGH = 250;
const u16 T_SAMPLE = 125;
const u16 T_HIGH_TAIL = 125;
const u16 T_START_HOLD = 250;
const u16 T_STOP_SETUP = 250;
const u16 T_BUS_FREE = 250;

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

inline macro send_byte_open_drain(u8 value) {
    OSR = ~value;
    repeat (8) {
        SDA.output_enable = OSR.shift_out(1);
        wait_cycles(T_LOW);
        SCL.release();
        wait_pin_high(SCL);
        wait_cycles(T_HIGH);
        SCL.drive_low();
    }
    SDA.release();
}

inline macro clock_target_ack() {
    SDA.release();
    wait_cycles(T_LOW);
    SCL.release();
    wait_pin_high(SCL);
    wait_cycles(T_SAMPLE);
    TMP = SDA.read();
    wait_cycles(T_HIGH_TAIL);
    SCL.drive_low();
}

inline macro clock_master_ack(bool acknowledge) {
    if (acknowledge) SDA.drive_low();
    else SDA.release();
    wait_cycles(T_LOW);
    SCL.release();
    wait_pin_high(SCL);
    wait_cycles(T_HIGH);
    SCL.drive_low();
    SDA.release();
}

inline macro start_or_repeated_start() {
    SDA.release();
    wait_cycles(T_LOW);
    SCL.release();
    wait_pin_high(SCL);
    wait_cycles(T_HIGH);
    SDA.drive_low();
    wait_cycles(T_START_HOLD);
    SCL.drive_low();
}

inline macro stop_condition() {
    SCL.drive_low();
    SDA.drive_low();
    wait_cycles(T_LOW);
    SCL.release();
    wait_pin_high(SCL);
    wait_cycles(T_STOP_SETUP);
    SDA.release();
    wait_cycles(T_BUS_FREE);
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

    // Require a stable idle bus before START.
    do {
        wait_pin_high(SCL);
        wait_pin_high(SDA);
        wait_cycles(T_BUS_FREE);
    } while (!SCL.read() || !SDA.read());
    SDA.drive_low();
    wait_cycles(T_START_HOLD);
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

`read_bits_open_drain` is also an inline macro with an explicit output operand:
it clocks eight input samples into `ISR`, waiting for SCL to actually rise on
every high phase. The code uses
the same queue frame and response events as the low-level listing. A compiler
would lower `send_byte_open_drain`, `clock_target_ack`, pin methods, queue
operations, and structured loops to the same `PIN`, `SHIFT`, `WAIT`, `FIFO`,
`ALU`, and `BRANCH` operations. The C-like syntax adds readability, not a
hardware call stack, hidden buffering, or protocol-specific opcodes.

An initial compiler could be a deliberately small source-to-assembly
translator: parse declarations, expressions, `if`/`while`, and inline macros;
allocate locals to the named registers; then emit labels and branches. A
register-allocation report and cycle listing should accompany the output so
users can inspect spills (which should be compile errors) and timing.

## Pseudocode

The syntax is illustrative. `JMP PIN SDA, label` branches when the sampled SDA
level is high. `IN` shifts sampled bits into the destination MSB-first, and
`OUT` shifts bits out MSB-first. `PUSH` and `PULL` transfer one byte.

```text
const SDA = pin_inout_0
const SCL = pin_inout_1

const EV_DATA = 0xD0
const EV_DONE = 0xD1
const OK = 0
const NACK_ADDRESS = 1
const NACK_DATA = 2
const BAD_SEGMENT_COUNT = 3

# Conservative 100 kHz timing at a 50 MHz engine clock.
# 250 cycles is 5 us; instruction overhead only lengthens each phase.
const T_LOW = 250
const T_HIGH = 250
const T_SAMPLE = 125
const T_HIGH_TAIL = 125
const T_START_HOLD = 250
const T_STOP_SETUP = 250
const T_BUS_FREE = 250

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

wait_bus_free:
    WAIT_PIN SCL, 1      # also honors clock stretching
    WAIT_PIN SDA, 1
    WAIT T_BUS_FREE
    SAMPLE TMP, SCL
    JZ TMP, wait_bus_free
    SAMPLE TMP, SDA
    JZ TMP, wait_bus_free
    PINDIRS SDA, 1       # START: SDA falls while SCL is high
    WAIT T_START_HOLD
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
    WAIT T_LOW
    PINDIRS SCL, 0       # release SCL; target may stretch it low
    WAIT_PIN SCL, 1
    WAIT T_SAMPLE
    IN ISR, SDA, 1
    WAIT T_HIGH_TAIL
    PINDIRS SCL, 1
    DECJNZ X, read_bit

    PUSHI EV_DATA        # may block with SCL low, before the ACK clock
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
waits until the actual pin is high, so a stretching target extends the high
phase rather than causing the master to sample or advance early.

```text
macro SEND_BYTE:
    XOR OSR, 0xFF         # map data 0 to drive-low, data 1 to release
    MOVI X, 8
send_bit:
    OUT PINDIRS, OSR, 1   # 1 drives the low output latch; 0 releases SDA
    WAIT T_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT T_HIGH
    PINDIRS SCL, 1
    DECJNZ X, send_bit
    PINDIRS SDA, 0        # release SDA for the target's ACK/NACK

macro ACK_SLOT:
    PINDIRS SDA, 0
    WAIT T_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT T_SAMPLE
    SAMPLE TMP, SDA
    WAIT T_HIGH_TAIL
    PINDIRS SCL, 1

macro MASTER_ACK:
    PINDIRS SDA, 1
    WAIT T_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT T_HIGH
    PINDIRS SCL, 1
    PINDIRS SDA, 0

macro MASTER_NACK:
    PINDIRS SDA, 0
    WAIT T_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT T_HIGH
    PINDIRS SCL, 1

macro REPEATED_START:
    PINDIRS SDA, 0
    WAIT T_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT T_HIGH
    PINDIRS SDA, 1
    WAIT T_START_HOLD
    PINDIRS SCL, 1

macro STOP:
    PINDIRS SCL, 1
    PINDIRS SDA, 1
    WAIT T_LOW
    PINDIRS SCL, 0
    WAIT_PIN SCL, 1
    WAIT T_STOP_SETUP
    PINDIRS SDA, 0
    WAIT T_BUS_FREE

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
  program has stored the current one.
- Pin sampling is synchronous and explicit. There is deliberately no pin-event
  FIFO; I2C timing is generated by the engine, and SCL is sampled for stretching.
- The RP2350 being faster than I2C is useful for keeping TX supplied and RX
  drained, but correctness comes from FIFO backpressure and scheduled pin
  sampling, not from assuming the host can recover lost pin transitions.

The host SPI clock and engine clock may be unrelated. If they are separate
clock domains in RTL, the host FIFOs must be safe across that boundary; this
document assumes that FIFO contract and does not specify its implementation.

## Deliberate first-version limits

This program supports 7-bit addresses, START/repeated-START/STOP, ACK/NACK,
blocking FIFO flow control, and clock stretching. It omits 10-bit addressing,
multi-master arbitration, bus-stuck recovery, and timeout policy. A timeout
could later use a generic cycle counter and branch, not an `I2C_TIMEOUT`
instruction. The 100 kHz timing constants are illustrative; faster modes need
separate cycle-audited constants and target-specific rise-time checks.

The proposed instruction set still needs area measurement and a written
encoding. If synthesis makes the generic ALU too expensive, the first
conservative reduction is to specialize it to move, XOR/immediate, increment,
decrement, and bit-test operations used by these protocol programs.