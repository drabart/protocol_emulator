module register_block #(
    parameter WIDTH = 16,
    parameter SIZE  = 4      // address width; 1<<SIZE registers
) (
    input                    clk,
    input                    rst_n,

    input                    writeback_enable,
    input  [SIZE-1:0]        writeback_select,
    input  [WIDTH-1:0]       writeback_value,

    input  [SIZE-1:0]        register_select_a,
    input  [SIZE-1:0]        register_select_b,

    output [WIDTH-1:0]       register_a,
    output [WIDTH-1:0]       register_b
);

    localparam DEPTH = (1 << SIZE);

    reg [WIDTH-1:0] registers [DEPTH-1:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < DEPTH; i = i + 1)
                registers[i] <= {WIDTH{1'b0}};
        end else if (writeback_enable) begin
            registers[writeback_select] <= writeback_value;
        end
    end

    assign register_a = registers[register_select_a];
    assign register_b = registers[register_select_b];

endmodule
