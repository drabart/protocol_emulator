`default_nettype none

// Single-clock byte queue. The one-byte SPI level register supports depths 1..255.
module payload_fifo #(parameter integer DEPTH = 128) (
    input wire clk, rst_n, flush,
    input wire push, pop,
    input wire [7:0] data_in,
    output wire [7:0] head,
    output wire [7:0] level,
    output wire full, empty
);
    localparam PTR_BITS = DEPTH > 1 ? $clog2(DEPTH) : 1;
    reg [PTR_BITS-1:0] wr_ptr, rd_ptr;
    reg [$clog2(DEPTH+1)-1:0] count;
    reg [7:0] storage [0:DEPTH-1];

    assign full = count == DEPTH;
    assign empty = count == 0;
    assign level = count;
    assign head = empty ? 8'd0 : storage[rd_ptr];
    wire enq = push && !full;
    wire deq = pop && !empty;

    always @(posedge clk) begin
        if (rst_n && !flush && enq)
            storage[wr_ptr] <= data_in;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            count <= 0;
        end else if (flush) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            count <= 0;
        end else begin
            if (enq) wr_ptr <= wr_ptr == DEPTH-1 ? 0 : wr_ptr + 1'b1;
            if (deq) rd_ptr <= rd_ptr == DEPTH-1 ? 0 : rd_ptr + 1'b1;
            case ({enq, deq})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: ;
            endcase
        end
    end
endmodule
