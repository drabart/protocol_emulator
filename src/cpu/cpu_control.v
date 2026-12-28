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
    wire [MSB:0] instruction;
    wire pc_next;

    fetch fetch1 {
        .rst_n,
        .clk

        .pc_sel,
        .pc_target(alu_out),

        .instruction,
        .pc_next
    };



    


endmodule