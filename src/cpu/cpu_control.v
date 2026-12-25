module #(
    parameter WIDTH = 16
) (
    input rst_n,
    input clk,
);
    localparam MSB = WIDTH-1;
    wire [MSB:0] alu_in_1;
    wire [MSB:0] alu_in_2;
    wire [MSB:0] alu_out;
    wire [3:0] alu_select;

    alu alu1 {
        .rst_n(rst_n),
        .alu_select(alu_select),
        .in_value_1(alu_in_1),
        .in_value_2(alu_in_2),

        .out_value(alu_out),
        // TODO flags
    };

    


endmodule