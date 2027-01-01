/*
 * Decode stage: instruction decoder and 16 x 16 register file.
 *
 * The register file is combinational on both read ports and is written on the
 * rising edge.  Write address and write data come from the control/datapath so
 * that loads, ALU results and CALL links can share the same port.
 */

module decode #(
  parameter int unsigned REG_AW = 4
) (
  input  logic              clk,
  input  logic              rst_n,

  input  pe16_pkg::word_t   instruction,

  input  logic              reg_write,
  input  logic [REG_AW-1:0] reg_write_addr,
  input  pe16_pkg::word_t   reg_write_data,

  input  logic [REG_AW-1:0] dbg_reg_sel,
  output pe16_pkg::word_t   dbg_reg_val,

  output pe16_pkg::decoded_t decoded,
  output pe16_pkg::word_t    reg_a,
  output pe16_pkg::word_t    reg_b
);

  pe16_pkg::decoded_t dec;

  always_comb begin
    dec = '0;
    dec.opcode = pe16_pkg::opcode_t'(instruction[15:12]);
    dec.ra     = instruction[11:8];
    dec.rb     = instruction[7:4];
    dec.addr12 = instruction[11:0];

    case (dec.opcode)
      pe16_pkg::OP_ALU: begin
        dec.a_sel = pe16_pkg::ALU_A_REG_A;
        dec.b_sel = pe16_pkg::ALU_B_REG;
        if (instruction[3:0] <= 4'd6) begin
          dec.alu_op = pe16_pkg::alu_op_t'(instruction[3:0]);
          case (instruction[3:0])
            4'd0, 4'd1, 4'd2, 4'd3, 4'd4: begin
              dec.reg_write   = 1'b1;
              dec.flags_write = 1'b1;
            end
            4'd5: begin
              dec.reg_write   = 1'b1;
              dec.flags_write = 1'b0;
            end
            4'd6: begin
              dec.reg_write   = 1'b0;
              dec.flags_write = 1'b1;
            end
            default: dec.illegal = 1'b1;
          endcase
        end else begin
          dec.illegal = 1'b1;
        end
      end

      pe16_pkg::OP_ADDI: begin
        dec.alu_op      = pe16_pkg::ALU_ADD;
        dec.a_sel       = pe16_pkg::ALU_A_REG_A;
        dec.b_sel       = pe16_pkg::ALU_B_IMM;
        dec.imm         = pe16_pkg::sext8(instruction[7:0]);
        dec.reg_write   = 1'b1;
        dec.flags_write = 1'b1;
      end

      pe16_pkg::OP_ORI: begin
        dec.alu_op      = pe16_pkg::ALU_OR;
        dec.a_sel       = pe16_pkg::ALU_A_REG_A;
        dec.b_sel       = pe16_pkg::ALU_B_IMM;
        dec.imm         = pe16_pkg::zext8(instruction[7:0]);
        dec.reg_write   = 1'b1;
        dec.flags_write = 1'b1;
      end

      pe16_pkg::OP_MOVI: begin
        dec.alu_op      = pe16_pkg::ALU_MOV;
        dec.a_sel       = pe16_pkg::ALU_A_REG_A;
        dec.b_sel       = pe16_pkg::ALU_B_IMM;
        dec.imm         = pe16_pkg::zext8(instruction[7:0]);
        dec.reg_write   = 1'b1;
        dec.flags_write = 1'b0;
      end

      pe16_pkg::OP_MOVH: begin
        dec.alu_op      = pe16_pkg::ALU_MOV;
        dec.a_sel       = pe16_pkg::ALU_A_REG_A;
        dec.b_sel       = pe16_pkg::ALU_B_IMM;
        dec.imm         = {instruction[7:0], 8'h00};
        dec.reg_write   = 1'b1;
        dec.flags_write = 1'b0;
      end

      pe16_pkg::OP_LW: begin
        dec.alu_op    = pe16_pkg::ALU_ADD;
        dec.a_sel     = pe16_pkg::ALU_A_REG_B;
        dec.b_sel     = pe16_pkg::ALU_B_IMM;
        dec.imm       = pe16_pkg::sext4(instruction[3:0]) << 1;
        dec.mem_size  = pe16_pkg::MEM_WORD;
        dec.mem_read  = 1'b1;
        dec.reg_write = 1'b1;
      end

      pe16_pkg::OP_LB: begin
        dec.alu_op    = pe16_pkg::ALU_ADD;
        dec.a_sel     = pe16_pkg::ALU_A_REG_B;
        dec.b_sel     = pe16_pkg::ALU_B_IMM;
        dec.imm       = pe16_pkg::sext4(instruction[3:0]);
        dec.mem_size  = pe16_pkg::MEM_BYTE;
        dec.mem_read  = 1'b1;
        dec.reg_write = 1'b1;
      end

      pe16_pkg::OP_SW: begin
        dec.alu_op    = pe16_pkg::ALU_ADD;
        dec.a_sel     = pe16_pkg::ALU_A_REG_B;
        dec.b_sel     = pe16_pkg::ALU_B_IMM;
        dec.imm       = pe16_pkg::sext4(instruction[3:0]) << 1;
        dec.mem_size  = pe16_pkg::MEM_WORD;
        dec.mem_write = 1'b1;
      end

      pe16_pkg::OP_SB: begin
        dec.alu_op    = pe16_pkg::ALU_ADD;
        dec.a_sel     = pe16_pkg::ALU_A_REG_B;
        dec.b_sel     = pe16_pkg::ALU_B_IMM;
        dec.imm       = pe16_pkg::sext4(instruction[3:0]);
        dec.mem_size  = pe16_pkg::MEM_BYTE;
        dec.mem_write = 1'b1;
      end

      pe16_pkg::OP_BCC: begin
        dec.a_sel = pe16_pkg::ALU_A_PC;
        dec.b_sel = pe16_pkg::ALU_B_IMM;
        dec.alu_op = pe16_pkg::ALU_ADD;
        dec.imm   = pe16_pkg::sext8(instruction[7:0]);
        if (instruction[11:8] <= 4'd7) begin
          dec.cond = pe16_pkg::cond_t'(instruction[11:8]);
        end else begin
          dec.illegal = 1'b1;
        end
      end

      pe16_pkg::OP_JMP: begin
        // Absolute address, no register write.
      end

      pe16_pkg::OP_CALL: begin
        dec.ra        = 4'd14;
        dec.reg_write = 1'b1;
      end

      pe16_pkg::OP_CTRL: begin
        if (instruction[11:8] <= 4'd3) begin
          dec.sys_op = pe16_pkg::sys_op_t'(instruction[11:8]);
          case (instruction[11:8])
            4'd0: begin
              // JR R[arg]
              dec.rb = instruction[7:4];
            end
            4'd1: begin
              // RET: decode reads R14 on port A.
              dec.ra = 4'd14;
            end
            4'd2, 4'd3: begin
              // HALT, NOP
            end
            default: dec.illegal = 1'b1;
          endcase
        end else begin
          dec.illegal = 1'b1;
        end
      end

      default: begin
        dec.illegal = 1'b1;
      end
    endcase
  end

  assign decoded = dec;

  register_block #(
    .WIDTH (pe16_pkg::XLEN),
    .SIZE  (REG_AW)
  ) u_regs (
    .clk              (clk),
    .rst_n            (rst_n),
    .writeback_enable (reg_write),
    .writeback_select (reg_write_addr),
    .writeback_value  (reg_write_data),
    .register_select_a(dec.ra),
    .register_select_b(dec.rb),
    .register_a       (reg_a),
    .register_b       (reg_b),
    .debug_select     (dbg_reg_sel),
    .debug_value      (dbg_reg_val)
  );

endmodule
