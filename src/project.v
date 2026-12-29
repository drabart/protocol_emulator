/*
 * Copyright (c) 2024 Your Name
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

/*
 * Bring-up top level: instruction + data SRAM and the register block.
 *
 * The three blocks run a self-checking sweep before SPI loading and PE16 execution:
 *
 *   1. sram_prog 1024x16 instruction SRAM: write/read {6'h2A, addr}
 *   2. sram_data  512x16 data SRAM:        write/read {7'h55, addr}
 *   3. register_block (16 x 16):           write/read {12'hA5C, index}
 *
 * Control and status:
 *   ui_in[0]   = host CS_n
 *   ui_in[1]   = 1: restart the sweep (level; hold high to stay in reset)
 *   ui_in[2] = host SCK, ui_in[3] = host MOSI
 *
 *   uo_out[0]   = busy
 *   uo_out[1]   = done (all three sweeps finished)
 *   uo_out[2]   = error (latched mismatch)
 *   uo_out[3]   = pass (done && !error)
 *   uo_out[6:4] = progress (instruction address bits [8:6]), [7] = host MISO
 *
 *   uio_out[7:0] = last read data, low byte (uio_oe = 8'hFF)
 *
 * Each single-port SRAM location costs three cycles (WRITE, READ, CHECK);
 * the register block costs two (WRITE, CHECK). The final read is
 * register 15, whose low byte is 0xcf.
 *
 * See docs/SRAM.md for the macro attachment and sizing.
 */
module tt_um_drabart_protocol_emulator (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  localparam DATA_W = 16;

  localparam [3:0] S_WRITE_I  = 4'd0;
  localparam [3:0] S_READ_I   = 4'd1;
  localparam [3:0] S_CHECK_I  = 4'd2;
  localparam [3:0] S_WRITE_D  = 4'd3;
  localparam [3:0] S_READ_D   = 4'd4;
  localparam [3:0] S_CHECK_D  = 4'd5;
  localparam [3:0] S_REG_WRITE = 4'd6;
  localparam [3:0] S_REG_CHECK = 4'd7;
  localparam [3:0] S_DONE     = 4'd8;

  reg [9:0]  addr;
  reg [3:0]  state;
  reg        error;
  reg        done;

  // Instruction: 1024 words, 10-bit address. Data: 512 words, 9-bit address.
  // Register file: 16 x 16, 4-bit index.
  wire [DATA_W-1:0] pat_i = {6'h2A, addr[9:0]};
  wire [DATA_W-1:0] pat_d = {7'h55, addr[8:0]};
  wire [DATA_W-1:0] pat_r = {12'hA5C, addr[3:0]};

  wire [DATA_W-1:0] instr_dout;
  wire [DATA_W-1:0] data_dout;
  wire [DATA_W-1:0] reg_a;
  wire [DATA_W-1:0] reg_b;

  wire restart = ui_in[1];

  wire instr_wen = (state == S_WRITE_I);
  wire instr_ren = (state == S_READ_I);
  wire data_wen  = (state == S_WRITE_D);
  wire data_ren  = (state == S_READ_D);
  wire reg_we    = (state == S_REG_WRITE);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      addr  <= 10'd0;
      state <= S_WRITE_I;
      error <= 1'b0;
      done  <= 1'b0;
    end else if (restart) begin
      addr  <= 10'd0;
      state <= S_WRITE_I;
      error <= 1'b0;
      done  <= 1'b0;
    end else begin
      case (state)
        S_WRITE_I: state <= S_READ_I;
        S_READ_I:  state <= S_CHECK_I;
        S_CHECK_I: begin
          if (instr_dout != pat_i)
            error <= 1'b1;
          if (addr == 10'd1023) begin
            addr  <= 10'd0;
            state <= S_WRITE_D;
          end else begin
            addr  <= addr + 10'd1;
            state <= S_WRITE_I;
          end
        end
        S_WRITE_D: state <= S_READ_D;
        S_READ_D:  state <= S_CHECK_D;
        S_CHECK_D: begin
          if (data_dout != pat_d)
            error <= 1'b1;
          if (addr == 10'd511) begin
            addr  <= 10'd0;
            state <= S_REG_WRITE;
          end else begin
            addr  <= addr + 10'd1;
            state <= S_WRITE_D;
          end
        end
        S_REG_WRITE: state <= S_REG_CHECK;
        S_REG_CHECK: begin
          if (reg_a != pat_r)
            error <= 1'b1;
          if (addr == 10'd15) begin
            state <= S_DONE;
            done  <= 1'b1;
          end else begin
            addr  <= addr + 10'd1;
            state <= S_REG_WRITE;
          end
        end
        default: state <= S_DONE;
      endcase
    end
  end

  reg run;
  wire control_write, run_value;
  wire passed = done && !error && !restart;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) run <= 1'b0;
    else if (!passed) run <= 1'b0;
    else if (control_write) run <= run_value;
  end
  wire executing = run && passed;
  wire loader_grant = passed && !run;
  wire tx_valid, tx_ready, rx_valid, rx_ready;
  wire [7:0] tx_byte, rx_byte;
  wire fetch_en, cpu_rd, cpu_wr, cpu_reg_we;
  wire [9:0] fetch_addr;
  wire [8:0] cpu_addr;
  wire [15:0] cpu_wdata, cpu_mask, cpu_reg_data;
  wire [3:0] cpu_ra, cpu_rb, cpu_wa;
  pe16_engine engine (
      .clk(clk), .rst_n(rst_n && executing),
      .instruction(instr_dout), .fetch_en(fetch_en), .fetch_addr(fetch_addr),
      .rd(cpu_rd), .wr(cpu_wr), .addr(cpu_addr), .wdata(cpu_wdata),
      .mask(cpu_mask), .rdata(data_dout),
      .ra(cpu_ra), .rb(cpu_rb), .wa(cpu_wa), .reg_we(cpu_reg_we),
      .reg_a(reg_a), .reg_b(reg_b), .wb(cpu_reg_data),
      .tx_valid(tx_valid), .tx_data(tx_byte), .tx_ready(tx_ready),
      .rx_valid(rx_valid), .rx_data(rx_byte), .rx_ready(rx_ready)
  );
  wire host_wr, host_rd, host_miso;
  wire [9:0] host_addr;
  wire [15:0] host_data, host_mask;

  host_program_loader loader (
      .clk(clk), .rst_n(rst_n), .grant(loader_grant), .cs_n(ui_in[0] || !ena),
      .sck(ui_in[2]), .mosi(ui_in[3]), .miso(host_miso),
      .mem_wr(host_wr), .mem_rd(host_rd), .word_addr(host_addr),
      .control_write(control_write), .run_value(run_value),
      .tx_ready(tx_ready), .tx_valid(tx_valid), .tx_data(tx_byte),
      .rx_valid(rx_valid), .rx_data(rx_byte), .rx_ready(rx_ready),
      .word_data(host_data), .word_mask(host_mask), .read_data(instr_dout)
  );

  RM_IHPSG13_1P_1024x16_c2_bm_bist sram_prog (
      .A_CLK(clk),
      .A_MEN(1'b1),
      .A_WEN(instr_wen || host_wr),
      .A_REN(instr_ren || host_rd || (executing && fetch_en)),
      .A_ADDR(executing ? fetch_addr : loader_grant ? host_addr : addr[9:0]),
      .A_DIN(loader_grant ? host_data : pat_i),
      .A_DOUT(instr_dout),
      .A_BM(loader_grant ? host_mask : 16'hffff),
      .A_DLY(1'b1),
      .A_BIST_CLK(1'b0),
      .A_BIST_EN(1'b0),
      .A_BIST_MEN(1'b0),
      .A_BIST_WEN(1'b0),
      .A_BIST_REN(1'b0),
      .A_BIST_ADDR(10'h0),
      .A_BIST_DIN(16'h0),
      .A_BIST_BM(16'h0)
  );

  RM_IHPSG13_1P_512x16_c2_bm_bist sram_data (
      .A_CLK(clk),
      .A_MEN(1'b1),
      .A_WEN(data_wen || (executing && cpu_wr)),
      .A_REN(data_ren || (executing && cpu_rd)),
      .A_ADDR(executing ? cpu_addr : addr[8:0]),
      .A_DIN(executing ? cpu_wdata : pat_d),
      .A_DOUT(data_dout),
      .A_BM(executing ? cpu_mask : 16'hFFFF),
      .A_DLY(1'b1),
      .A_BIST_CLK(1'b0),
      .A_BIST_EN(1'b0),
      .A_BIST_MEN(1'b0),
      .A_BIST_WEN(1'b0),
      .A_BIST_REN(1'b0),
      .A_BIST_ADDR(9'h0),
      .A_BIST_DIN(16'h0),
      .A_BIST_BM(16'h0)
  );

  register_block #(
      .WIDTH(DATA_W),
      .SIZE (4)
  ) registers (
      .clk              (clk),
      .rst_n            (rst_n),
      .writeback_enable (executing ? cpu_reg_we : reg_we),
      .writeback_select (executing ? cpu_wa : addr[3:0]),
      .writeback_value  (executing ? cpu_reg_data : pat_r),
      .register_select_a(executing ? cpu_ra : addr[3:0]),
      .register_select_b(executing ? cpu_rb : 4'd0),
      .register_a       (reg_a),
      .register_b       (reg_b)
  );

  reg [DATA_W-1:0] shown;
  always @(*) begin
    case (state)
      S_WRITE_I, S_READ_I, S_CHECK_I:       shown = instr_dout;
      S_WRITE_D, S_READ_D, S_CHECK_D:       shown = data_dout;
      S_REG_WRITE, S_REG_CHECK, S_DONE:     shown = reg_a;
      default:                              shown = 16'h0000;
    endcase
  end

  assign uo_out[0]   = (state != S_DONE);   // busy
  assign uo_out[1]   = done;
  assign uo_out[2]   = error;
  assign uo_out[3]   = done && !error;      // pass
  assign uo_out[6:4] = addr[8:6];
  assign uo_out[7] = host_miso;

  assign uio_out = shown[7:0];
  assign uio_oe  = 8'hFF;

  // Unused inputs/outputs (kept so lint does not warn about them)
  wire _unused = &{ui_in[7:4], uio_in, reg_b, 1'b0};

endmodule
