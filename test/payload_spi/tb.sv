`timescale 1ns/1ps
module tb #(parameter DEPTH = 128);
    reg clk = 0, rst_n = 1, cs_n = 1, sck = 0, mosi = 0;
    always #10 clk = !clk;
    wire miso, tx_valid, rx_ready;
    reg tx_ready = 0, rx_valid = 0;
    wire [7:0] tx_data;
    reg [7:0] rx_data = 0;
    host_program_loader #(.FIFO_DEPTH(DEPTH)) dut (
        .clk(clk), .rst_n(rst_n), .grant(1'b1), .cs_n(cs_n),
        .sck(sck), .mosi(mosi), .miso(miso), .read_data(16'd0),
        .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_data(tx_data),
        .rx_valid(rx_valid), .rx_data(rx_data), .rx_ready(rx_ready)
    );

    reg [7:0] reply;
    task transfer(input [7:0] value);
        integer i;
        for (i=7; i>=0; i=i-1) begin
            mosi = value[i];
            #27;
            reply[i] = miso;
            sck = 1;
            #27 sck = 0;
        end
    endtask
    task start_cmd(input [7:0] cmd);
        cs_n = 0;
        #15;
        transfer(cmd);
    endtask
    task finish_cmd;
        #10 cs_n = 1;
        #140;
    endtask
    task check_read(input [7:0] expected);
        transfer(0);
        transfer(0);
        transfer(0);
        if (reply !== expected)
            $fatal(1, "SPI read got %h expected %h", reply, expected);
    endtask
    task check_levels(input [7:0] tx, rx);
        start_cmd(8'he2); // Read both level registers, increment enabled.
        check_read(tx);
        check_read(rx);
        finish_cmd();
    endtask

    integer i;
    initial begin
        #1 rst_n = 0;
        #100 rst_n = 1;
        check_levels(0, 0);
        start_cmd(8'h20);
        for (i=0; i<DEPTH+1; i=i+1) transfer(i);
        finish_cmd();
        check_levels(DEPTH, 0);
        start_cmd(8'h83);
        transfer(0);
        if (reply !== 3) $fatal(1, "missing overflow fault");
        finish_cmd();
        // Drain TX and fill RX on the independent core clock while SCK is idle.
        @(negedge clk);
        for (i=0; i<DEPTH; i=i+1) begin
            if (!tx_valid || tx_data !== i[7:0] || !rx_ready)
                $fatal(1, "engine stream mismatch at %d", i);
            tx_ready = 1;
            rx_valid = 1;
            rx_data = ~i;
            @(negedge clk);
        end
        if (tx_valid || rx_ready) $fatal(1, "wrong full/empty flags");
        @(negedge clk); // One extra write while full must preserve all queued bytes.
        rx_valid = 0;
        tx_ready = 0;
        check_levels(0, DEPTH);
        start_cmd(8'ha1);
        finish_cmd(); // A command alone must not consume data.
        start_cmd(8'ha1);
        for (i=0; i<DEPTH; i=i+1) check_read(~i);
        check_read(0);
        finish_cmd();
        check_levels(0, 0);

        @(negedge clk);
        rx_valid = 1;
        @(negedge clk);
        rx_valid = 0;
        start_cmd(8'h20);
        transfer(8'hbe);
        finish_cmd();
        check_levels(1, 1);
        start_cmd(8'h24);
        transfer(1);
        finish_cmd();
        check_levels(0, 1);
        start_cmd(8'h25);
        transfer(1);
        finish_cmd();
        check_levels(0, 0);
        $display("PASS payload SPI, depth %0d", DEPTH);
        $finish;
    end
endmodule
