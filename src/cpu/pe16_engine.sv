// PE16 core with external instruction SRAM, data SRAM and register file.
module pe16_engine (
    input logic clk, rst_n,
    input pe16_pkg::word_t instruction, rdata, reg_a, reg_b,
    output logic fetch_en, rd, wr, reg_we,
    output logic [9:0] fetch_addr,
    output logic [8:0] addr,
    output logic [3:0] ra, rb, wa,
    output pe16_pkg::word_t wdata, mask, wb,
    input logic tx_valid, rx_ready,
    input logic [7:0] tx_data,
    output logic tx_ready, rx_valid,
    output logic [7:0] rx_data
);
    pe16_pkg::decoded_t decoded;
    pe16_pkg::flags_t flags, alu_flags;
    pe16_pkg::write_src_t wb_source;
    pe16_pkg::word_t result;
    logic [9:0] pc;
    wire [15:0] pc_plus_1 = {6'b0, pc + 10'd1};
    logic pc_write, flags_write, load, store;
    wire tx_port = result == 16'hff20;
    wire rx_port = result == 16'hff22;
    wire ram = result < 16'h0400;
    wire wait_fifo = (decoded.mem_read && tx_port && !tx_valid) ||
                     (decoded.mem_write && rx_port && !rx_ready);
    wire byte_access = decoded.mem_size == pe16_pkg::MEM_BYTE;

    decode decoder (.instruction(instruction), .decoded(decoded));
    execute datapath (.decoded(decoded), .reg_a(reg_a), .reg_b(reg_b),
                      .pc_plus_1(pc_plus_1), .alu_result(result), .alu_flags(alu_flags));
    cpu_control control (
        .clk(clk), .rst_n(rst_n), .mem_wait(wait_fifo), .decoded(decoded),
        .flags(flags), .reg_a(reg_a), .reg_b(reg_b), .pc_plus_1(pc_plus_1),
        .alu_result(result), .fetch_req(fetch_en), .pc_write(pc_write),
        .pc_next(fetch_addr), .reg_write(reg_we), .reg_write_addr(wa),
        .reg_write_src(wb_source), .flags_write(flags_write),
        .mem_read(load), .mem_write(store), .halted(), .illegal(), .state()
    );
    assign ra = decoded.ra;
    assign rb = decoded.rb;
    assign rd = load && ram;
    assign wr = store && ram;
    assign addr = result[9:1];
    assign mask = byte_access ? (result[0] ? 16'hff00 : 16'h00ff) : 16'hffff;
    assign wdata = byte_access ? {2{reg_a[7:0]}} : reg_a;
    assign tx_ready = rst_n && load && tx_port;
    assign rx_valid = rst_n && store && rx_port;
    assign rx_data = reg_a[7:0];

    // Data SRAM returns a word on the next cycle. Retain the matching lane
    // or the FIFO byte sampled on the handshake until load writeback.
    logic load_ram, load_byte, high_lane;
    logic [7:0] io_byte;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc <= 0;
            flags <= '0;
            load_ram <= 0;
            load_byte <= 0;
            high_lane <= 0;
            io_byte <= 0;
        end else begin
            if (pc_write) pc <= fetch_addr;
            if (flags_write) flags <= alu_flags;
            if (load && !wait_fifo) begin
                load_ram <= ram;
                load_byte <= byte_access;
                high_lane <= result[0];
                io_byte <= tx_port ? tx_data : 0;
            end
        end
    end

    always_comb begin
        case (wb_source)
            pe16_pkg::WRITE_PC1: wb = pc_plus_1;
            pe16_pkg::WRITE_LOAD:
                if (!load_ram) wb = {8'b0, io_byte};
                else if (load_byte) wb = {8'b0, high_lane ? rdata[15:8] : rdata[7:0]};
                else wb = rdata;
            default: wb = result;
        endcase
    end
endmodule
