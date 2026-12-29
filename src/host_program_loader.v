`default_nettype none

module host_program_loader #(parameter integer FIFO_DEPTH = 128) (
    input wire clk, rst_n, grant,
    input wire cs_n, sck, mosi,
    output wire miso,
    output wire control_write, run_value,
    output wire mem_wr, mem_rd,
    output wire [9:0] word_addr,
    output wire [15:0] word_data, word_mask,
    input wire [15:0] read_data,
    // Engine-side ready/valid streams, sampled on clk.
    output wire tx_valid, output wire [7:0] tx_data, input wire tx_ready,
    input wire rx_valid, input wire [7:0] rx_data, output wire rx_ready
);
    localparam [5:0] STATUS = 6'h03, ADDR_L = 6'h10, ADDR_H = 6'h11, DATA = 6'h12;
    localparam [5:0] TX_DATA = 6'h20, RX_DATA = 6'h21, TX_LEVEL = 6'h22,
                     RX_LEVEL = 6'h23, TX_FLUSH = 6'h24, RX_FLUSH = 6'h25;
    wire selected = rst_n && !cs_n;
    wire last_bit, miso_oe, serial_out;
    wire [7:0] incoming;
    reg [7:0] reply;
    host_spi_shift shifter (
        .rst_n(rst_n), .cs_n(cs_n), .sck(sck), .mosi(mosi), .miso(serial_out),
        .miso_oe(miso_oe), .rx_last_bit(last_bit), .rx_byte(incoming), .tx_next_byte(reply)
    );
    assign miso = miso_oe && serial_out;

    reg command_seen, reading, increment, data_phase;
    reg [5:0] reg_addr;
    reg [15:0] byte_addr;
    reg fault;
    wire dummy_end = command_seen && reading && reg_addr == DATA && !data_phase;
    wire [5:0] next_reg = !command_seen ? incoming[5:0] :
                          increment ? reg_addr + 6'd1 : reg_addr;
    wire next_read = command_seen ? reading : incoming[7];
    // A FIFO read takes a request byte, a turnaround byte, then a result byte.
    // No speculative dequeue when CS rises after the last result.
    reg [1:0] fifo_phase;
    wire fifo_read = command_seen && reading &&
                     (reg_addr == RX_DATA || reg_addr == TX_LEVEL || reg_addr == RX_LEVEL);
    wire fifo_hold = fifo_read && fifo_phase != 2;
    wire fifo_request = fifo_read && last_bit && fifo_phase == 0;
    wire peripheral_write = command_seen && !reading && last_bit &&
                      (reg_addr == 6'h04 || reg_addr == TX_DATA || reg_addr == TX_FLUSH || reg_addr == RX_FLUSH);
    wire data_done = last_bit && command_seen && reg_addr == DATA && !dummy_end;
    wire addr_valid = byte_addr < 16'd2048;
    wire [15:0] next_addr = data_done && addr_valid ? byte_addr + 16'd1 : byte_addr;
    wire prefetch = last_bit && !dummy_end && !fifo_hold && next_read && next_reg == DATA;
    wire store = data_done && !reading;

    reg request, acknowledge, capturing;
    reg [10:0] request_addr;
    reg [7:0] request_data, response_data;
    reg [5:0] request_reg;
    reg request_write, response_failed;
    (* async_reg = "true" *) reg [1:0] request_sync, ack_sync, grant_sync;
    wire idle = request == ack_sync[1];
    wire issue = request_sync[1] != acknowledge && !capturing;
    wire sram_issue = issue && request_reg == DATA;
    assign mem_wr = sram_issue && grant && request_write;
    assign mem_rd = sram_issue && grant && !request_write;
    assign word_addr = request_addr[10:1];
    assign word_data = {2{request_data}};
    assign word_mask = request_addr[0] ? 16'hff00 : 16'h00ff;

    assign control_write = issue && request_reg == 6'h04;
    assign run_value = request_data[0];

    wire tx_full, tx_empty, rx_full;
    wire [7:0] tx_level, rx_level, rx_head;
    wire tx_push = issue && request_reg == TX_DATA;
    wire rx_pop = issue && request_reg == RX_DATA;
    wire tx_flush = issue && request_reg == TX_FLUSH;
    wire rx_flush = issue && request_reg == RX_FLUSH;
    assign tx_valid = !tx_empty && !tx_flush;
    assign rx_ready = !rx_full && !rx_flush;

    payload_fifo #(.DEPTH(FIFO_DEPTH)) tx_queue (
        .clk(clk), .rst_n(rst_n), .flush(tx_flush), .push(tx_push),
        .data_in(request_data), .pop(tx_valid && tx_ready), .head(tx_data),
        .level(tx_level), .full(tx_full), .empty(tx_empty)
    );
    payload_fifo #(.DEPTH(FIFO_DEPTH)) rx_queue (
        .clk(clk), .rst_n(rst_n), .flush(rx_flush), .push(rx_valid && rx_ready),
        .data_in(rx_data), .pop(rx_pop), .head(rx_head),
        .level(rx_level), .full(rx_full), .empty()
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            request_sync <= 0;
            capturing <= 0;
            acknowledge <= 0;
            response_data <= 0;
            response_failed <= 0;
        end else begin
            request_sync <= {request_sync[0], request};
            capturing <= issue;
            if (issue) begin
                response_failed <= (sram_issue && !grant) || (tx_push && tx_full);
                case (request_reg)
                    RX_DATA: response_data <= rx_head;
                    TX_LEVEL: response_data <= tx_level;
                    RX_LEVEL: response_data <= rx_level;
                    default: ;
                endcase
            end
            if (capturing) begin
                if (request_reg == DATA)
                    response_data <= request_addr[0] ? read_data[15:8] : read_data[7:0];
                acknowledge <= request_sync[1];
            end
        end
    end

    reg read_issued;
    reg [7:0] read_result;
    always @(posedge sck or negedge selected) begin
        if (!selected) begin
            command_seen <= 0;
            reading <= 0;
            increment <= 0;
            data_phase <= 0;
            fifo_phase <= 0;
            reg_addr <= 0;
            read_result <= 0;
            read_issued <= 0;
        end else if (last_bit) begin
            command_seen <= 1;
            if (!command_seen) begin
                reading <= incoming[7];
                increment <= incoming[6];
            end
            data_phase <= dummy_end;
            fifo_phase <= fifo_hold ? fifo_phase + 1'b1 : 0;
            if (fifo_request) read_issued <= idle;
            if (fifo_read && fifo_phase == 1)
                read_result <= read_issued && idle ? response_data : 0;
            if (!dummy_end && !fifo_hold) reg_addr <= next_reg;
            if (prefetch) read_issued <= next_addr < 16'd2048 && idle && grant_sync[1];
            if (dummy_end)
                read_result <= read_issued && idle && !response_failed ? response_data : 0;
        end
    end

    reg ack_seen;
    always @(posedge sck or negedge rst_n) begin
        if (!rst_n) begin
            ack_sync <= 0;
            grant_sync <= 0;
            ack_seen <= 0;
            byte_addr <= 0;
            request <= 0;
            request_reg <= DATA;
            request_write <= 0;
            request_addr <= 0;
            request_data <= 0;
            fault <= 0;
        end else begin
            ack_sync <= {ack_sync[0], acknowledge};
            grant_sync <= {grant_sync[0], grant};
            ack_seen <= ack_sync[1];
            if (last_bit && command_seen && !reading) begin
                case (reg_addr)
                    ADDR_L: byte_addr[7:0] <= incoming;
                    ADDR_H: byte_addr[15:8] <= incoming;
                    STATUS: if (incoming[1]) fault <= 0;
                    default: ;
                endcase
            end
            if (data_done) byte_addr <= next_addr;
            if (idle && (fifo_request || peripheral_write ||
                         (grant_sync[1] && ((store && addr_valid) ||
                          (prefetch && next_addr < 16'd2048))))) begin
                request <= !request;
                request_reg <= fifo_request || peripheral_write ? reg_addr : DATA;
                request_write <= store || peripheral_write;
                request_addr <= store ? byte_addr[10:0] : next_addr[10:0];
                request_data <= incoming;
            end
            if (((fifo_request || peripheral_write) && !idle) ||
                (fifo_read && last_bit && fifo_phase == 1 && (!read_issued || !idle)) ||
                (store && (!addr_valid || !idle || !grant_sync[1])) ||
                (last_bit && dummy_end && (!read_issued || !idle || response_failed)) ||
                (ack_seen != ack_sync[1] && request_write && response_failed))
                fault <= 1;
        end
    end

    always @* begin
        reply = 0;
        if (command_seen && reading)
            case (reg_addr)
                6'h00: reply = 8'h50;
                6'h01: reply = 8'h45;
                6'h02: reply = 8'h01;
                STATUS: reply = {6'd0, fault, grant_sync[1] && idle};
                ADDR_L: reply = byte_addr[7:0];
                ADDR_H: reply = byte_addr[15:8];
                RX_DATA, TX_LEVEL, RX_LEVEL: if (fifo_phase == 2) reply = read_result;
                DATA: if (data_phase) reply = read_result;
                default: ;
            endcase
    end
endmodule
