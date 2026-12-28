module execute #(
    parameter DATA_W = 16
) (
    input rst_n,

    input [DATA_W-1:0] pc_next, 
    input [DATA_W-1:0] register_a,
    input [DATA_W-1:0] register_b,
    input [7:0] imm8,

    input alu_a_sel,
    input alu_b_sel,

    input [3:0] alu_op_sel
);
    enum logic {SEL_PC, SEL_RA} e_alu_input_1;
    enum logic {SEL_RB, SEL_IMM} e_alu_input_2;
    
    wire [DATA_W-1:0] imm_extended;
    wire [DATA_W-1:0] alu_in_1;
    wire [DATA_W-1:0] alu_in_2;

    always_comb begin
        if (!rst_n) begin
            imm_extended = 0;
            alu_in_1 = 0;
            alu_in_2 = 0;
        end
        else begin 
            imm_extended = {{8,imm8[7]} imm8[7:0]};
            
            case (alu_a_sel)
                SEL_PC: alu_in_1 = pc_next;
                SEL_RA: alu_in_1 = register_a;
            endcase

            case (alu_b_sel)
                SEL_RB: alu_in_1 = register_b;
                SEL_IMM: alu_in_1 = imm_extended;
            endcase
        end
    end

    alu alu1 {
        .rst_n(rst_n),
        .alu_select(alu_op_sel),
        .in_value_1(alu_in_1),
        .in_value_2(alu_in_2),

        .out_value(alu_out),
        // TODO flags
    };
endmodule