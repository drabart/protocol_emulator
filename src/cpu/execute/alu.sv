module alu #(
    parameter WIDTH = 16,
) (
    input rst_n;

    input [3:0] alu_select,
    input [WIDTH-1:0] in_value_1,
    input [WIDTH-1:0] in_value_2,

    output [WIDHT-1:0] out_value,
    output flag_zero, // Z
    output flag_msb, // N
    output flag_carry, // C
    output flag_overflow // V
);
    enum logic[3:0] e_alu_select {
        ADD, SUB, AND, OR, XOR, MOV, CMP
    };

    always @(*) begin
        if (!rst_n) begin
            flag_zero = flag_msb = flag_carry = flag_overflow = 0;
            out_value = 0;
        end
        else begin
            flag_carry = flag_overflow = 0;
            case (alu_select)
            ADD: begin
                out_value = in_value_1 + in_value_2;
                flag_overflow = in_value_1[WIDHT-1] & in_value_2[WIDHT-1];
                flag_carry = in_value_1[WIDHT-1] & in_value_2[WIDHT-1];
            end
            SUB: begin
                out_value = in_value_1 - in_value_2;
                flag_carry = in_value_1 >= in_value_2;
                // TODO
            end
            AND: out_value = in_value_1 & in_value_2;
            OR: out_value = in_value_1 | in_value_2;
            XOR: out_value = in_value_1 ^ in_value_2;
            MOV: out_value = in_value_2;
            CMP: begin
                flag_carry = in_value_1 >= in_value_2;
                // TODO
            end

            default: out_value = WIDTH'd0;
            endcase
            
            flag_zero = out_value == 0;
            flag_msb = out_value[WIDHT-1];
        end
    end

endmodule