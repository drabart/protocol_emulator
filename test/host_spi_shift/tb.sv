`timescale 1ns/1ps
module tb;
    reg rst_n = 1, cs_n = 0, sck = 0, mosi = 0;
    wire miso, miso_oe, rx_last_bit;
    wire [7:0] rx_byte;
    reg [7:0] tx_next_byte = 0;
    integer received = 0;
    reg [7:0] last_byte;

    host_spi_shift dut (.*);

    always @(posedge sck)
        if (rx_last_bit) begin
            last_byte <= rx_byte;
            tx_next_byte <= rx_byte;
            received <= received + 1;
        end

    task transfer(input [7:0] send_byte, input [7:0] expect_byte);
        integer idx;
        integer initial_count;
        begin
            initial_count = received;
            for (idx = 7; idx >= 0; idx = idx - 1) begin
                mosi = send_byte[idx];
                #10;
                if ({miso_oe, miso} !== {1'b1, expect_byte[idx]})
                    $fatal(1, "MISO mismatch at bit %0d", idx);
                sck = 1;
                #10 sck = 0;
            end
            #1;
            if (received != initial_count + 1 || last_byte !== send_byte)
                $fatal(1, "RX mismatch");
        end
    endtask

    initial begin
        #1 rst_n = 0;
        #1 cs_n = 1;
        #1 rst_n = 1;
        #2 cs_n = 0;
        transfer(8'h95, 8'h00);
        transfer(8'h63, 8'h95);
        repeat (7) begin #10 sck = 1; #10 sck = 0; end
        #2 cs_n = 1;
        #2;
        if (miso_oe !== 0) $fatal(1, "MISO still enabled");
        repeat (9) begin #10 sck = 1; #10 sck = 0; end
        if (received != 2) $fatal(1, "Deselected/partial byte accepted");
        cs_n = 0;
        transfer(8'ha7, 8'h00);
        #10 sck = 1;
        #5 rst_n = 0;
        #1;
        if (miso_oe !== 0) $fatal(1, "MISO enabled during reset");
        #4 sck = 0;
        #5 rst_n = 1;
        transfer(8'hc3, 8'h00);
        $display("PASS: host_spi_shift");
        $finish;
    end
endmodule
