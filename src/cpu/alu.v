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
    output flag_overflow, // V
    output writeback;
);
    always @(*) begin
        if (!rst_n) begin
            flag_zero = flag_msb = flag_carry = flag_overflow = 0;
            out_value = 0;
        end
        else begin
            flag_carry = flag_overflow = 0;
            writeback = 1;
            case (alu_select)
            4'd0: begin
                out_value = in_value_1 + in_value_2;
                flag_overflow = in_value_1[WIDHT-1] & in_value_2[WIDHT-1];
                flag_carry = in_value_1[WIDHT-1] & in_value_2[WIDHT-1];
            end
            4'd1: begin
                out_value = in_value_1 - in_value_2;
                flag_carry = in_value_1 >= in_value_2;
                // TODO
            end
            4'd2: out_value = in_value_1 & in_value_2;
            4'd3: out_value = in_value_1 | in_value_2;
            4'd4: out_value = in_value_1 ^ in_value_2;
            4'd5: out_value = in_value_2;
            4'd6: begin
                writeback = 0;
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