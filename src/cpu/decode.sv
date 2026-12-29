// PE16 instruction decoder. The register file is shared with the bring-up self-test.
module decode (
  input pe16_pkg::word_t instruction,
  output pe16_pkg::decoded_t decoded
);
  localparam REG_AW = pe16_pkg::REG_AW;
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

endmodule
