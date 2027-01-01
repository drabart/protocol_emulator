/*
 * PE16 ALU.
 *
 * Purely combinational.  The flag register lives in the CPU top and only
 * updates when the decoded instruction says so; this module simply computes
 * the flags for the selected operation (C and V are forced to zero for the
 * logical operations, as required by the ISA).
 */

module alu (
  input  pe16_pkg::alu_op_t op,
  input  pe16_pkg::word_t   a,
  input  pe16_pkg::word_t   b,

  output pe16_pkg::word_t   result,
  output pe16_pkg::flags_t  flags
);

  localparam int unsigned W = pe16_pkg::XLEN;

  logic [W:0] sum;
  logic [W:0] diff;

  always_comb begin
    sum    = {1'b0, a} + {1'b0, b};
    diff   = {1'b0, a} - {1'b0, b};
    result = '0;
    flags  = '0;

    case (op)
      pe16_pkg::ALU_ADD: begin
        result = sum[W-1:0];
        flags.z = (result == '0);
        flags.n = result[W-1];
        flags.c = sum[W];
        flags.v = (a[W-1] == b[W-1]) &&
                  (result[W-1] != a[W-1]);
      end

      pe16_pkg::ALU_SUB: begin
        result = diff[W-1:0];
        flags.z = (result == '0);
        flags.n = result[W-1];
        flags.c = ~diff[W];  // no borrow: C = 1 when a >= b
        flags.v = (a[W-1] != b[W-1]) &&
                  (result[W-1] != a[W-1]);
      end

      pe16_pkg::ALU_AND: begin
        result = a & b;
        flags.z = (result == '0);
        flags.n = result[W-1];
      end

      pe16_pkg::ALU_OR: begin
        result = a | b;
        flags.z = (result == '0);
        flags.n = result[W-1];
      end

      pe16_pkg::ALU_XOR: begin
        result = a ^ b;
        flags.z = (result == '0);
        flags.n = result[W-1];
      end

      pe16_pkg::ALU_MOV: begin
        result = b;
        // MOV does not update flags; flags_write is low in decode.
      end

      pe16_pkg::ALU_CMP: begin
        result = diff[W-1:0];
        flags.z = (result == '0);
        flags.n = result[W-1];
        flags.c = ~diff[W];
        flags.v = (a[W-1] != b[W-1]) &&
                  (result[W-1] != a[W-1]);
      end

      default: begin
        result = '0;
      end
    endcase
  end

endmodule
