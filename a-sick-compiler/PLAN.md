# a-sick-compiler Implementation Plan

Status: **M0 and M1 implemented and tested.** M2+ remain planned; see section 9.
Target ISA source of truth: [`../docs/instruction_set.md`](../docs/instruction_set.md).

This document plans a deliberately small single-file compiler from the C-like
source style used by the protocol proposals to PE16 machine code. The goal is
simplicity and inspectability, not optimization. The compiler is organized as
explicit nanopasses in the style of *Essentials of Compilation*: each pass has
one input intermediate language (IL), one output IL, one module, and tests.

## 1. Scope and non-goals

The compiler will:

- Read one source file.
- Support the small language subset needed by the shared-frame I2C master and
  UART duplex examples.
- Lower all source primitives to PE16 instructions from `docs/instruction_set.md`
  plus a provisional memory-mapped IO (MMIO) peripheral ABI.
- Use PE16 registers and the 1 KiB data SRAM; allow spills to data memory and
  diagnose capacity overflow.
- Emit a flat 16-bit instruction image plus a human-readable listing/map.

The compiler will **not**:

- Link multiple files, load object files, or support separate compilation.
- Implement pointers, heap allocation, general arrays, structs, or runtime
  functions/subroutines. `inline macro` expands at compile time.
- Implement interrupts, `PUSH`/`POP`, hardware shift registers, timer/event
  peripherals, or `@periodic` in v0. Those are optional peripheral/source
  features not present in the authoritative minimal ISA.
- Add new CPU instructions. The only machine instructions emitted are those
  defined in `docs/instruction_set.md`.

## 2. Authoritative target facts

From `docs/instruction_set.md` and the current RTL (`src/cpu/`):

- 16-bit fixed-length instructions, 4-bit primary opcode; formats and encodings
  exactly as in `docs/instruction_set.md`.
- 16 x 16-bit registers, `R0`-`R13` general purpose. `R14` is link register and
  `R15` stack pointer **by convention only**. No hardwired zero register.
- Implemented instructions in the authoritative minimal set:
  `ADD`, `SUB`, `AND`, `OR`, `XOR`, `MOV`, `CMP` (`op=0x0`, funct 0-6),
  `ADDI`, `ORI`, `MOVI`, `MOVH` (`0x1`-`0x4`),
  `LW`, `LB`, `SW`, `SB` (`0x8`-`0xB`),
  `Bcc` conditions `EQ`, `NE`, `CS`, `CC`, `MI`, `PL`, `GE`, `LT` (`0xC`),
  `JMP` (`0xD`), `CALL` (`0xE`),
  `JR`, `RET`, `HALT`, `NOP` (`0xF` subops 0-3).
- **Missing operations the compiler must synthesize:** shifts, rotates, `NOT`,
  immediate `AND`/`XOR`/`CMP`, `PUSH`/`POP`, and every pin/wait/FIFO/timer/
  event instruction. There is no `WAIT` or `IN`/`OUT` instruction.
- Flags: `ADD`, `SUB`, `AND`, `OR`, `XOR`, `CMP`, `ADDI`, `ORI` update flags.
  `MOV`, `MOVI`, `MOVH`, loads, stores, branches, jumps, calls, `HALT`, and
  `NOP` leave flags unchanged. `MOVI`/`MOVH` do not set Z, so do not branch on
  them without a compare or another flag-setting operation.
- Memory: byte-addressed, little-endian; `LW`/`SW` use `off4` scaled by 2,
  `LB`/`SB` use byte offset; word accesses ignore address bit 0; loads/stores
  do not change flags. `off4` range is -8..+7 (`-16..+14` bytes for word
  access, `-8..+7` bytes for byte access).
- Branches: `Bcc` offset is signed word offset from `PC+1`, range -128..+127.
  `JMP`/`CALL` use absolute 12-bit word address 0..4095.
- Current RTL capacities: 1024 x 16 instruction SRAM (10-bit word address) and
  512 x 16 data SRAM (1 KiB, byte address `0x0000`-`0x03FF`). The ISA describes
  wider addresses; the compiler will enforce the current configured capacities
  and diagnose overflow instead of wrapping.
- Reset: `PC=0`, `flags=0`, output port 0, halted 0. General registers are not
  guaranteed to contain zero and must be initialized by generated code.
- Current RTL has no SPI host, pins, FIFOs, frame divider, or timer MMIO yet;
  only the CPU, loader, and debug outputs exist. The peripheral side is a
  provisional ABI (`src/Target/PE16/MMIO.hs`) until the RTL defines it.

## 3. Discrepancies found and resolution

`docs/instruction_set.md` wins whenever the older proposals disagree. The two
proposal files have been updated with architecture notes and corrected claims.

| Old proposal statement | Authoritative target / resolution |
|---|---|
| PIO-like engine with `PIN`, `SHIFT`, `WAIT`, `FIFO`, `TIMER`/`EVENT` instruction families. | PE16 has only ALU/immediate/load-store/branch/jump/control instructions. All I/O lowers to MMIO loads/stores plus ALU/branch poll loops. |
| "There is no general RAM"; locals that cannot get registers are compile errors. | PE16 has 512x16 (1 KiB) addressable data SRAM. Locals/spills may live in data memory; only the 1 KiB budget is a hard limit. |
| `A`, `B`, `C`, `D`, `X`, `TMP` plus hardware `OSR`/`ISR` shift registers. | PE16 has `R0`-`R15`; `OSR`/`ISR` become ordinary `u8` source variables allocated like other variables. Shifts are synthesized with ALU operations. |
| `XOR OSR, 0xFF`, `IN`/`OUT`, bit-set pseudo-ops, decrement-and-branch. | No immediate XOR, shift, or `IN`/`OUT` in `instruction_set.md`. Emit mask load + `XOR`/`AND`/`CMP`, shift loops/doubling, `ADDI -1` + `Bcc NE`. |
| `====`, `WAIT.NEW`, `WAIT.PIN`, `WAIT.FRAMES`, `WAIT.EVENT` are engine waits/opcodes. | They are source-level poll-loop macros over memory-mapped frame-status/input registers. The divider latches samples and sets a flag; the CPU polls with `LB` and `Bcc`. |
| `PULL.BLOCK`/`PUSH.BLOCK`/`TRY` are a FIFO opcode family with atomic mode bit. | No FIFO opcode. Blocking pulls/pushes poll MMIO status then access data; `TRY` is a status check/branch/data sequence. Atomicity/ordering must be guaranteed by the MMIO FIFO contract. |
| Optional timer/event extension uses `TIMER`/`EVENT`/`WAIT.EVENT` operations. | It would be an optional MMIO peripheral plus poll/ack loops; not in PE16 ISA and deferred from v0. Shared-frame UART is the v0 target. |
| `@periodic` pads with `WAIT`. | No PE16 wait instruction; deferred. Timing is based on hardware frame ticks; compiler emits a static cycle report. |
| Only four byte registers plus special counters suffice; no stack. | 16x16-bit registers and addressable data memory exist; `CALL` writes `R14` with no hardware stack. v0 language has no runtime calls; a software stack/frame is used only for compiler spills. |
| Clock divider is programmed by build metadata; compiler timing proof required. | Compiler can emit `FRAME_CYCLES` metadata/code with the RTL-defined mechanism; it reports cycle counts and only rejects statically provable frame overruns. |
| Proposal C source has no total-memory/spill accounting. | Compiler reports register/spill slots, data bytes, and instruction words, and errors when configured limits are exceeded. |

An additional MMIO address conflict was noted: `slop_docs/14-pe16-isa.md`
suggests peripheral registers at `0x0100`-`0x015F`, but the current 1 KiB data
SRAM already occupies `0x0000`-`0x03FF`. The compiler therefore uses one
provisional non-overlapping base (`0x8000` in the first draft target module) and
keeps all addresses in `Target/PE16/MMIO.hs`; this must be reconciled with the
RTL memory map before hardware integration.

## 4. Source language subset (v0)

The source syntax follows the proposal listings closely but is statically typed
and small. One file contains declarations plus one `@entry program`.

### Top-level items

```text
const u8|u16 NAME = constExpr;
enum Name { A, B = constExpr, ... }
pin<open_drain|digital_out|digital_in> NAME = pin_inout(n) | pin_out(n) | pin_in(n);
fifo<u8> name;              // logically bound to host TX or RX by method use
T NAME;                     // persistent variable, T = u8/u16/bool/enum/uN
reg<T> NAME [= constExpr];  // same as above, explicit persistent declaration
counter NAME;               // alias for u16
counter<uN> NAME;           // alias for uN
shift_out NAME;             // alias for u8 with shift_out() helper
shift_in NAME;              // alias for u8 with shift helper
inline macro NAME(params) { statements }
@entry program NAME { statements }
```

- Declarations are normalized by desugaring; `counter`, `shift_out`,
  `shift_in`, and `reg` carry no special hardware on PE16.
- At most one TX-used FIFO and one RX-used FIFO are allowed. Method direction
  decides binding: `.pull()`/`.try_pop()` is TX, `.push()`/`.try_push()` is RX.
- `inline macro` is expanded inline at compile time. Parameters are scalars,
  pins, or explicit lvalue parameters (`into ISR`). Macro locals and labels are
  freshly renamed per expansion. Recursive macros are an error. Expansion size
  is bounded so code-size errors are reported at the macro call site.
- Predeclared constants used by the examples: `LOW=0`, `HIGH=1`, `WRITE=0`,
  `READ=1`, `OK=0`, `NACK_ADDRESS=1`, `NACK_DATA=2`,
  `BAD_SEGMENT_COUNT=3`, `EDGE_FALLING`/`SOFTWARE` are recognised only if the
  optional timer feature is enabled (rejected in v0). Source may also declare
  `EV_DATA`/`EV_DONE` explicitly.

### Types and values

- Runtime values are 16-bit unsigned words. `u8`, `u16`, `bool`, enums, and
  `uN` (`1 <= N <= 16`) carry a width; comparisons are unsigned; `bool` is
  normalized to 0/1.
- Assignment and declaration narrow/mask to the declared width. Arithmetic and
  bitwise expressions evaluate in 16 bits; post-operation narrowing uses the
  same mask rule. There is no signed type in v0 (PE16 has signed branch
  conditions available for future use).
- All variables are initialized deterministically: a declaration with an
  initializer executes that initializer at the declaration/prologue; without
  one it is initialized to 0. This avoids relying on PE16 GPR reset state.
- No pointers, arrays, structs, heap, or escaping references.

### Expressions

- Literals: decimal, `0x` hex, `0b` binary, `_` separators, `true`/`false`.
- Identifiers, constants, enum members, parentheses.
- Unary `-`, `~`, `!`.
- Binary `+`, `-`, `&`, `|`, `^`, `<<`, `>>`, `==`, `!=`, `<`, `<=`, `>`,
  `>=`, `&&`, `||` (no multiply/divide in v0; unused by proposal programs).
- Ternary `?:` may be parsed and desugared to a conditional expression if
  needed by the timer example; v0 baseline does not need it.
- Builtins/methods:
  - `pin.read()`, `pin.write(value)`, `pin.drive_low()`, `pin.release()`,
    `pin.output_enable = expr` (open-drain/high and release semantics fixed by
    the pin kind).
  - `tx.pull()`, `tx.try_pop(into lvalue)`, `rx.push(value)`,
    `rx.try_push(value)`.
  - `value.bit(index)`, `lvalue.set_bit(index, value)`,
    `shiftValue.shift_out(n)` (returns outgoing MSB and shifts left),
    `shiftValue.shift_in(value)` / assignment forms.
  - `====;` statement, prefix `==== pin` expression, `wait_frames(n)`,
    `wait_pin(pin, level)` (source sugar for poll loops).
  - `wait_event(mask)` and timer methods are parsed only as optional extended
    syntax and rejected with a clear diagnostic in v0.

### Statements and control flow

- Blocks, variable declarations with optional initializer, assignment,
  compound assignment if present in examples (`+=`, etc.), `++`/`--`.
- `if (expr) stmt [else stmt]`, `while (expr) stmt`, `do stmt while (expr);`,
  `repeat (expr) stmt` (runtime-counted loop; count evaluated once; zero skips),
  `loop stmt`, `break [label]`, `continue [label]`.
- Labels `name: stmt` and `continue label;` / `goto label;` (the I2C example
  uses `request:`/`segment:` with `continue label` as a backward jump). Label
  targets are restricted to the same program body; after macro expansion all
  labels are unique. Unlabeled `continue` targets the nearest loop.
- No `return`, nested functions, or runtime `CALL` in v0. The program ends with
  the control flow's final `HALT`.

## 5. Provisional MMIO lowering contract

Because `docs/instruction_set.md` defines no I/O instructions or addresses, the
compiler isolates all device knowledge in `Target/PE16/MMIO.hs`. The map below
is a **provisional first draft**, to be updated when peripheral RTL exists:

- Base `0x8000`, non-overlapping with the current data SRAM
  (`0x0000`-`0x03FF`).
- Pin block: separate readable buffered input byte(s) for dedicated inputs and
  `in/out` pins; writable output latch byte(s) and direction/output-enable
  byte(s). Pin declarations resolve to a bank + bit at compile time. Open-drain
  `drive_low` enables output with latch 0; `release` clears output-enable;
  `write(HIGH)` on an output drives 1; `pin.read()` reads the buffered frame
  sample.
- Frame/divider block: divider reload low/high bytes, frame status (latched
  new-frame flag / frame counter and overrun status), and frame-flag clear.
  A fresh-frame wait clears/snapshots the flag and polls until the next tick is
  observed. Exact flag-clear semantics need confirmation with RTL.
- Host FIFO block: TX status (nonempty), TX data (read pops), RX status (space
  available/full), RX data (write pushes), plus flush/error flags if present.
  Blocking operations are status poll loops; `TRY` reads status once, branches,
  then performs the data access and yields a boolean. With one engine consumer
  for TX and one producer for RX, status-before-data is safe as long as the host
  only adds TX data and drains RX data; the final ABI must document this.
- Optional timer/event/shift blocks are reserved but unused in v0.

Lowering rules:

- Every pin/FIFO/wait operation expands into `LB`/`SB` (or `LB`/`SB` to status
  plus data) and `Bcc` poll loops. All generated labels are fresh and local.
- A pin register shared by several pins requires compile-time mask
  read-modify-write sequences (`LB`, `AND`/`OR` with loaded mask constants,
  `SB`).
- Constant `FRAME_CYCLES` (if declared) is emitted as build metadata in the
  listing/map for the host loader, or as explicit MMIO initialization once the
  RTL/loader mechanism is defined; it is not silently inserted as an
  instruction sequence unless that target option is enabled.
- The compiler reports generated poll-loop instruction/cycle cost; it warns on
  statically provable frame-budget overruns.

## 6. Compiler passes (explicit layers)

Each row is one Haskell module, one input IL, one output IL, and one
independently testable transformation. The textbook-style pipeline is:

```text
source text
  -> Parse                 Surface AST
  -> Desugar               Core
  -> Uniquify              Core
  -> RemoveComplexOperands CoreANF
  -> ExplicateControl      Cfg
  -> SelectInstructions    Asm (virtual regs, PE16 ops, symbolic refs)
  -> AssignHomes           AsmHomes (physical regs + stack slots)
  -> PatchInstructions     AsmPatched (encodable PE16 sequences only)
  -> PreludeAndConclusion  AsmFinal
  -> LayoutAndEmit         Image (words, listing, map)
```

| # | Pass | Module | Input -> output | Responsibility |
|---:|---|---|---|---|
| 0 | Parse | `Language.Parser` | text -> `Surface` | Megaparsec lexer/parser, source spans, comments `//` and `/* */`, operator precedence, declarations and statements. |
| 1 | Desugar | `Passes.Desugar` | `Surface` -> `Core` | Evaluate constants/enums; normalize declarations; expand inline macros hygienically; desugar `repeat`/`loop`/`++` and builtins to Core expressions/primitives; insert deterministic initializers; reject unsupported timers/`@periodic`; validate types/widths and macro recursion. |
| 2 | Uniquify | `Passes.Uniquify` | `Core` -> `Core` | Rename every variable, macro local, and label to a unique ID while keeping original names/spans for diagnostics. |
| 3 | RemoveComplexOperands | `Passes.RemoveComplex` | `Core` -> `CoreANF` | A-normal form: every operation takes atoms (constants/variables) and binds results to fresh temporaries in left-to-right order; flatten nested expressions and `try_*`/bit/pin calls; preserve widths/masks. |
| 4 | ExplicateControl | `Passes.ExplicateControl` | `CoreANF` -> `Cfg` | Convert structured statements to basic blocks with explicit tails (`Goto`, `If`, `Halt`); lower `if`/`while`/`do`/`repeat`/labels/`continue`/`break`, short-circuit `&&`/`||`, and boolean conditions. |
| 5 | SelectInstructions | `Passes.SelectInstructions` | `Cfg` -> `Asm` | Select PE16 instruction sequences over virtual registers. Lower ALU/immediates, synthesize shifts/masks/bit ops, lower each pin/FIFO/frame primitive to MMIO `LB`/`SB`/`LW`/`SW` plus poll-loop CFG labels, and turn conditions into `Cmp` + `Bcc` sequences. Use pseudo `Li16` for 16-bit constants and symbolic MMIO/frame references. Never emit an instruction outside `instruction_set.md`. |
| 6 | AssignHomes | `Passes.AssignHomes` | `Asm` -> `AsmHomes` | Liveness analysis over the CFG, interference graph, greedy coloring into 11 allocatable registers (`R0`-`R10`; `R11` address scratch, `R12`/`R13` spill scratch, `R14` unused, `R15` frame/SP). Uncolored virtual registers spill to stack slots; insert spill loads/stores and compute frame usage. Report register/spill map. |
| 7 | PatchInstructions | `Passes.PatchInstructions` | `AsmHomes` -> `AsmPatched` | Make every instruction encodable: expand `Li16` as `MOVI`/`MOVH`/`ORI`, materialize addresses when an `off4` offset does not fit (using reserved scratch registers, without clobbering live values), legalize remaining two-address constraints, and enforce that no flag-clobbering instruction is inserted between `CMP` and its consuming `Bcc`. |
| 8 | PreludeAndConclusion | `Passes.PreludeAndConclusion` | `AsmPatched` -> `AsmFinal` | If a frame is used, initialize `R15` to the configured stack top (e.g. `0x03FE`) in the prelude; ensure program body ends in `HALT`. Do not rely on GPR reset value. |
| 9 | LayoutAndEmit | `Passes.LayoutAndEmit` | `AsmFinal` -> `Image` | Assign labels/word addresses; iteratively relax out-of-range `Bcc` to inverted `Bcc` over `JMP` trampoline; check `JMP`/`CALL` 12-bit and current 1024-word instruction capacity; check data-frame/static-memory limit; encode 16-bit words; emit `.hex` image, `.lst` listing, and map/usage report. |

### Pass implementation notes

- **`Core` primitives vs PE16:** Core keeps target-independent primitive names
  (`PinRead`, `PinWrite`, `FifoPullBlock`, `FifoTryPop`, `WaitFrame`,
  `ShiftOut`, `BitGet`, etc.) so desugaring/uniquify/control-flow passes stay
  readable. `SelectInstructions` is the only pass that imports
  `Target.PE16.MMIO` and knows addresses/status bits.
- **Width and arithmetic:** `RemoveComplexOperands` makes width-mask points
  explicit; `SelectInstructions` emits masking only where the declared width is
  not 16 bits and where an operation can exceed it. All shifts mask to the
  declared width. `~x` emits mask load + `XOR`; `x & mask`, `x | mask`, and
  comparisons against constants materialize constants in temporaries because
  PE16 has no immediate AND/XOR/CMP.
- **Constants:** `MOVI` covers 0..255; `MOVH` covers `hi8 << 8`; both bytes use
  `MOVH` then `ORI`. `0x0000` uses `MOVI 0`; keep flag behavior in mind
  (`ORI` sets flags, `MOVH`/`MOVI` do not).
- **Shifts:** shifts by compile-time constants are expanded inline (left shift:
  repeated `ADD`/mask or multiply-free doubling; right shift: bit extraction/
  accumulation loop or unrolled bit tests). Variable shifts compile to a
  counted loop with fresh labels and masks. No runtime helper `CALL` is needed.
- **Two-address ALU:** Select emits an explicit copy when destination differs
  from first source, or uses deadness/liveness-friendly temporaries; `CMP` has
  no register write. Branches always follow the `CMP`/flag producer
  immediately; Patch never inserts between them.
- **AssignHomes simplicity:** use standard textbook liveness fixed point,
  interference graph, and greedy coloring by degree; no coalescing, move
  elimination, rematerialization, or fancy spill heuristics in v0. Spill slots
  are 16-bit word-aligned even for u8 values to keep addressing simple.
- **Memory addressing:** `R15` points to the stack top; frame slots use
  negative offsets. `PatchInstructions` uses legal `off4` when possible and
  otherwise builds the address in a reserved scratch register. Global/persistent
  variables in v0 are part of the single program frame (no recursion), with
  initializers emitted at program entry.
- **Output formats:** `.hex` has one 4-hex-digit 16-bit word per line starting
  at address 0 (matching the host loader's word image); `.lst` shows word
  address, encoded word, mnemonic/operands, and source location/symbols; the
  listing/map reports register homes, spill slots, data bytes, instruction
  words, labels, and optional `FRAME_CYCLES` metadata. No linker or relocations
  in the output.

## 7. Module and dependency layout

Dependencies stay intentionally tiny:

- Production: `base`, `megaparsec`, `containers`, `text`. Add
  `parser-combinators` only if `Control.Monad.Combinators.Expr` is used for
  operator precedence; otherwise use a small hand-written precedence layer.
  No lenses, `mtl` dependency, CLI parser library, or pretty-printer library in
  v0; CLI uses `getArgs` and rendering uses `Text`/`Show`.
- Tests: start with plain executables/assertions or add `tasty` +
  `tasty-hunit` only if the test suite outgrows simple harnesses.
- `package.yaml` is the source of truth for Stack/hpack; update it and let
  hpack regenerate the `.cabal` file. Keep all modules exporting explicit
  names because the existing GHC options include `-Wmissing-export-lists`.

Suggested modules:

```text
app/Main.hs                         single-file CLI
src/Lib.hs                          public pipeline entry point
src/Language/Syntax.hs              Surface AST and source spans
src/Language/Parser.hs              Megaparsec parser/lexer
src/Language/Pretty.hs              diagnostic/IL rendering
src/IL/Core.hs                      desugared typed AST + primitives
src/IL/CoreANF.hs                   A-normal form
src/IL/Cfg.hs                       basic blocks / control-flow IL
src/IL/Asm.hs                       abstract PE16 asm + homes/patched forms
src/Passes/Desugar.hs
src/Passes/Uniquify.hs
src/Passes/RemoveComplex.hs
src/Passes/ExplicateControl.hs
src/Passes/SelectInstructions.hs
src/Passes/AssignHomes.hs
src/Passes/PatchInstructions.hs
src/Passes/PreludeAndConclusion.hs
src/Passes/LayoutAndEmit.hs
src/Target/PE16/ISA.hs              instruction/condition types
src/Target/PE16/Encode.hs           16-bit encoder + disassembler for listing
src/Target/PE16/MMIO.hs             provisional device map and lowering tables
test/                               per-pass, interpreter, and fixture tests
```

CLI v0: `a-sick-compiler INPUT.asick` reads exactly one file, writes
`INPUT.hex` and `INPUT.lst` next to it (or to stdout with an explicit option if
needed), reports errors with file:line:column to stderr, and exits nonzero on
error. A development-only `--dump <pass>` may print one IL layer for debugging;
it is not a language feature.

## 8. Verification plan

Follow the textbook style: make each layer inspectable and testable on its own.

1. **Encoder golden tests:** every instruction/condition/function in
   `docs/instruction_set.md`, immediate sign/zero extension, branch offset
   formula, memory `off4` scaling, control field layout; compare listing
   disassembly against encoding.
2. **Per-pass golden tests:** small fixtures whose expected output at each layer
   (`Surface`, `Core`, `CoreANF`, `Cfg`, `Asm`, `AsmHomes`, `AsmPatched`,
   `Image`) is reviewed. Pretty-printers make diffs readable.
3. **IL interpreters/equivalence checks:** a tiny `CoreANF`/`Cfg` interpreter for
   source semantics and a PE16 instruction-set simulator (with exact flags,
   memory, cycles, and a fake MMIO peripheral) so compiled programs can be run
   without RTL. Each pass can be checked against the previous layer on the
   fixture corpus where the layers share observable semantics.
4. **Boundary tests:** `Bcc` at ±127/±128 and long-branch trampoline relaxation,
   `JMP`/instruction capacity 1024, data stack/frame capacity 1024 bytes,
   `off4` +7/-8 byte and +7/-8 word boundaries, 16-bit constant expansion cases,
   spill path, shifts by 0/1/7/8/variable, u8 mask/wraparound.
5. **Example fixtures:** compile the shared-frame I2C master and UART duplex
   source programs (adapted to the v0 language subset) and run them on the
   simulator with a scripted host FIFO and I2C/UART pin model. Check the I2C
   host queue format/ACK/NACK cases and UART TX/RX behavior, backpressure, and
   timing/cycle report.
6. **RTL cross-check:** once the loader/peripheral MMIO exists, load emitted
   `.hex` words into the cocotb/RTL testbench. Until then, use the current CPU
   RTL for arithmetic/branch/memory-only programs through the parallel loader
   and test the peripheral-dependent programs in the simulator.
7. **Diagnostics tests:** parse errors with spans, duplicate/undefined names,
   width/memory/code-size overflow, recursive macro, unsupported timer/`@periodic`
   feature, illegal branch/call range, and report contents.

## 9. Implementation milestones

Ordered to keep a working compiler at each step; do not build later features
before earlier layers are testable.

- **M0 - Target skeleton [done]:** add `megaparsec` dependency, define
  `Target/PE16/ISA.hs` + `Encode.hs`, encoder tests, CLI skeleton, and a PE16
  reference simulator in tests.
- **M1 - Minimal front end to image [done]:** parse consts, `u8`/`u16` variables,
  expressions, assignment, `if`/`while`, macros; implement passes
  Parse/Desugar/Uniquify/RemoveComplex/Explicate/Select/AssignHomes/Patch/
  Prelude/Layout; run arithmetic/loop programs in the simulator.
- **M2 - Working memory and allocation:** globals/persistent variables, stack
  slots, spill insertion, width masking, shifts/bit operations, memory and
  branch-range diagnostics.
- **M3 - Peripheral lowering:** provisional MMIO map, pin methods, `====`,
  `wait_frames`, blocking/Try FIFOs, `repeat`, labels/`continue`, `do/while`,
  enums; compile and simulate the I2C master.
- **M4 - UART baseline:** compile and simulate the shared-frame UART using
  `TRY` FIFOs and enum state; add cycle/usage reporting. RTL co-simulation when
  the peripheral/loader is wired.
- **M5 - Optional/cleanup:** optional static timing checker and timer/event MMIO
  lowering only if the RTL peripheral is actually added; otherwise keep v0
  small.

## 10. Open decisions to settle with RTL

- Final MMIO base, register offsets, pin bit mapping, frame-flag clear/read
  semantics, FIFO status polarity/atomic contract, and divider programming
  mechanism. All of these are isolated in `Target/PE16/MMIO.hs` and must match
  the peripheral RTL before hardware use.
- Whether hardware shift registers, FIFO wakeup events, or timer/event channels
  are added; v0 does not require them.
- Whether the final program memory/data memory sizes differ from the current
  1024x16 / 512x16; keep them as constants in the target module and enforce
  them in layout/homes.
- Whether later versions support runtime functions/`CALL` (would add `R14`
  save/restore conventions and a potential software stack) or simple arrays.
  Neither is needed for the two baseline protocols.
