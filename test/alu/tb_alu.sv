`timescale 1ns/1ps

module tb_alu;
  logic [3:0]  op;
  pe16_pkg::word_t a;
  pe16_pkg::word_t b;
  pe16_pkg::word_t result;
  pe16_pkg::flags_t flags;

  logic z;
  logic n;
  logic c;
  logic v;

  alu dut (
    .op    (pe16_pkg::alu_op_t'(op)),
    .a     (a),
    .b     (b),
    .result(result),
    .flags (flags)
  );

  assign z = flags.z;
  assign n = flags.n;
  assign c = flags.c;
  assign v = flags.v;

endmodule
