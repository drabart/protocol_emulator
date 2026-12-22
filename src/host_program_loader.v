`default_nettype none

module host_program_loader (
    input wire clk, rst_n, grant,
    input wire cs_n, sck, mosi,
    output wire miso,
    output wire mem_wr, mem_rd,
    output wire [9:0] word_addr,
    output wire [15:0] word_data, word_mask,
    input wire [15:0] read_data
);
    localparam [5:0] STATUS = 6'h03, ADDR_L = 6'h10, ADDR_H = 6'h11, DATA = 6'h12;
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
    wire data_done = last_bit && command_seen && reg_addr == DATA && !dummy_end;
    wire addr_valid = byte_addr < 16'd2048;
    wire [15:0] next_addr = data_done && addr_valid ? byte_addr + 16'd1 : byte_addr;
    wire prefetch = last_bit && !dummy_end && next_read && next_reg == DATA;
    wire store = data_done && !reading;

    reg request, acknowledge, capturing;
    reg [10:0] request_addr;
    reg [7:0] request_data, response_data;
    reg request_write, response_failed;
    (* async_reg = "true" *) reg [1:0] request_sync, ack_sync, grant_sync;
    wire idle = request == ack_sync[1];
    wire issue = request_sync[1] != acknowledge && !capturing;
    assign mem_wr = issue && grant && request_write;
    assign mem_rd = issue && grant && !request_write;
    assign word_addr = request_addr[10:1];
    assign word_data = {2{request_data}};
    assign word_mask = request_addr[0] ? 16'hff00 : 16'h00ff;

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
            if (issue) response_failed <= !grant;
            if (capturing) begin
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
            if (!dummy_end) reg_addr <= next_reg;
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
            if ((store && addr_valid || prefetch && next_addr < 16'd2048) &&
                idle && grant_sync[1]) begin
                request <= !request;
                request_write <= store;
                request_addr <= store ? byte_addr[10:0] : next_addr[10:0];
                request_data <= incoming;
            end
            if ((store && (!addr_valid || !idle || !grant_sync[1])) ||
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
                DATA: if (data_phase) reply = read_result;
                default: ;
            endcase
    end
endmodule
