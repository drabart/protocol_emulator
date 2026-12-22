`default_nettype none

module host_spi_shift (
    input  wire       rst_n,
    input  wire       cs_n,
    input  wire       sck,
    input  wire       mosi,
    output wire       miso,
    output wire       miso_oe,
    output wire       rx_last_bit,
    output wire [7:0] rx_byte,
    input  wire [7:0] tx_next_byte
);
    reg [2:0] bit_index;
    reg [6:0] rx_shift;
    reg [7:0] tx_shift;

    wire selected = rst_n && !cs_n;
    assign miso_oe = selected;
    assign miso = tx_shift[7];
    assign rx_byte = {rx_shift, mosi};
    assign rx_last_bit = selected && bit_index == 3'd7;

    always @(posedge sck or negedge selected) begin
        if (!selected) begin
            bit_index <= 3'd0;
            rx_shift <= 7'd0;
        end else begin
            bit_index <= bit_index + 3'd1;
            rx_shift <= rx_byte[6:0];
        end
    end

    always @(negedge sck or negedge selected) begin
        if (!selected)
            tx_shift <= 8'd0;
        else if (bit_index == 3'd0)
            tx_shift <= tx_next_byte;
        else
            tx_shift <= {tx_shift[6:0], 1'b0};
    end
endmodule
