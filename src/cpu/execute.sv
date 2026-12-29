/*
 * Execute stage: operand selection and ALU.
 *
 * The ALU is reused for three jobs:
 *   - normal ALU / immediate operations
 *   - data-memory effective address (base + scaled offset)
 *   - branch target (PC+1 + signed offset)
 * Decode selects the operands through the decoded struct, so there is no
 * separate address adder.
 */

module execute (
  input  pe16_pkg::decoded_t decoded,
  input  pe16_pkg::word_t    reg_a,
  input  pe16_pkg::word_t    reg_b,
  input  pe16_pkg::word_t    pc_plus_1,

  output pe16_pkg::word_t    alu_result,
  output pe16_pkg::flags_t   alu_flags
);

  pe16_pkg::word_t alu_a;
  pe16_pkg::word_t alu_b;

  always_comb begin
    case (decoded.a_sel)
      pe16_pkg::ALU_A_REG_A: alu_a = reg_a;
      pe16_pkg::ALU_A_REG_B: alu_a = reg_b;
      pe16_pkg::ALU_A_PC:    alu_a = pc_plus_1;
      default:               alu_a = reg_a;
    endcase

    alu_b = (decoded.b_sel == pe16_pkg::ALU_B_IMM) ? decoded.imm : reg_b;
  end

  alu u_alu (
    .op     (decoded.alu_op),
    .a      (alu_a),
    .b      (alu_b),
    .result (alu_result),
    .flags  (alu_flags)
  );

endmodule
