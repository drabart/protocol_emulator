module decode #(
    parameter WIDHT = 16,
) (
    input rst_n,
    input [WIDHT-1:0] instruction,

    // ALU
    output wire[3:0] opcode;
    output wire[3:0] ra;
    output wire[3:0] rb;
    output wire[3:0] funct;
    // ALU imm    
    output wire[7:0] imm8;
    // memory
    output wire[3:0] rt;
    output wire[3:0] base
    output wire[3:0] off4;
    // branch
    output wire[3:0] cond;
    output wire[7:0] off8;
    // jump
    output wire[11:0] addr12;
    // control
    output wire[3:0] subop;
    output wire[3:0] arg;
    output wire[3:0] imm4;

    output alu_select_input_1,
    output alu_select_input_2,

    output pc_sel,
);
    enum logic {SEL_PC, SEL_RA} e_alu_input_1;
    enum logic {SEL_RB, SEL_IMM} e_alu_input_2;
    enum logic[3:0] {
        OP_ALU, OP_ADDI, OP_ORI, OP_MOVI, 
        OP_MOVH, OP_RES1, OP_RES2, OP_RES3,
        OP_LW, OP_LB, OP_SW, OP_SB,
        OP_BCC, OP_JMP, OP_CALL, OP_CONT
    } e_opcode;

    always @(*) begin
        if (!rst_n) begin
            opcode = ra = rt = cond = subop = rb = base = arg = funct = off4 = imm4 = 0;
            imm8 = off8 = 0;
            addr12 = 0;

            alu_select_input_1 = 0;
            alu_select_input_2 = 0;
            pc_sel = 0;
        end
        else begin
            opcode = instruction[15:12];
            ra = rt = cond = subop = instruction[11:8];
            rb = base = arg = instruction[7:4];
            funct = off4 = imm4 = instruction[3:0];
            imm8 = off8 = instruction[7:0];
            addr12 = instruction[11:0];
            
            case (opcode)
                OP_JMP: alu_select_input_1 = SEL_PC;
                default: alu_select_input_1 = SEL_RA;
            endcase

            case (opcode)
                OP_ADDI, OP_ORI, OP_MOVI, OP_MOVH:
                    alu_select_input_2 = SEL_IMM;
                default: alu_select_input_2 = SEL_RB;
            endcase
        end
    end

endmodule