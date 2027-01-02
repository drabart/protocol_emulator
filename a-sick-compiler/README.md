# a-sick-compiler

Compiler for the PE16 protocol-program source language. See [PLAN.md](PLAN.md)
for the nanopass architecture, source-language subset, target mapping, and PDF
proposal discrepancy notes. Milestones M0 (PE16 ISA/encoder/simulator) and M1
(minimal source-to-image compiler) are implemented; build with `stack build`
and test with `stack test`. Compile a source file with
`stack exec -- a-sick-compiler-exe examples/playground.asick` (`.hex` only);
add `--listing`/`-l` to also emit `.lst` disassembly/report.
