/*
 * Copyright (c) 2024 Your Name
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

/*
 * Bring-up top level: one IHP 512x16 single-port SRAM hard macro.
 *
 * Step 1 of the memory bring-up. The block runs a self-checking write/read
 * sweep so the hard macro is really used before the CPU exists (an unconnected
 * cell would be optimized away). Add sram_data as the next step once this
 * passes; see docs/SRAM.md.
 *
 * Control and status:
 *   ui_in[0]   = unused
 *   ui_in[1]   = 1: restart the sweep (level; hold high to stay in reset)
 *   ui_in[7:2] = unused
 *
 *   uo_out[0]   = busy
 *   uo_out[1]   = done (one full sweep finished)
 *   uo_out[2]   = error (latched mismatch)
 *   uo_out[3]   = pass (done && !error)
 *   uo_out[7:4] = current address bits [8:5] (progress)
 *
 *   uio_out[7:0] = read data low byte (uio_oe = 8'hFF)
 *
 * Each single-port block takes one operation per cycle. A location costs
 * three cycles: WRITE, READ, CHECK (the macro output is registered, so the
 * data is compared in the cycle after the read is issued).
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

  localparam ADDR_W = 9;        // 512 words
  localparam DATA_W = 16;

  localparam [1:0] S_WRITE = 2'd0;
  localparam [1:0] S_READ  = 2'd1;
  localparam [1:0] S_CHECK = 2'd2;
  localparam [1:0] S_DONE  = 2'd3;

  reg [ADDR_W-1:0] addr;
  reg [1:0]        state;
  reg              error;
  reg              done;

  // Address-dependent pattern: a stuck address or data bit shows up as a
  // mismatch, and the low byte is predictable in the testbench (0xff).
  wire [DATA_W-1:0] pattern = {7'h55, addr};
  wire [DATA_W-1:0] sram_dout;

  wire restart = ui_in[1];

  wire sram_men = 1'b1;
  wire sram_wen = (state == S_WRITE);
  wire sram_ren = (state == S_READ);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      addr  <= {ADDR_W{1'b0}};
      state <= S_WRITE;
      error <= 1'b0;
      done  <= 1'b0;
    end else if (restart) begin
      addr  <= {ADDR_W{1'b0}};
      state <= S_WRITE;
      error <= 1'b0;
      done  <= 1'b0;
    end else begin
      case (state)
        S_WRITE: state <= S_READ;
        S_READ:  state <= S_CHECK;
        S_CHECK: begin
          if (sram_dout != pattern)
            error <= 1'b1;
          if (addr == {ADDR_W{1'b1}}) begin
            state <= S_DONE;
            done  <= 1'b1;
          end else begin
            addr  <= addr + 1'b1;
            state <= S_WRITE;
          end
        end
        default: state <= S_DONE;
      endcase
    end
  end

  RM_IHPSG13_1P_512x16_c2_bm_bist sram_prog (
      .A_CLK(clk),
      .A_MEN(sram_men),
      .A_WEN(sram_wen),
      .A_REN(sram_ren),
      .A_ADDR(addr),
      .A_DIN(pattern),
      .A_DOUT(sram_dout),
      .A_BM(16'hFFFF),
      .A_DLY(1'b1),
      .A_BIST_CLK(1'b0),
      .A_BIST_EN(1'b0),
      .A_BIST_MEN(1'b0),
      .A_BIST_WEN(1'b0),
      .A_BIST_REN(1'b0),
      .A_BIST_ADDR(9'b0),
      .A_BIST_DIN(16'b0),
      .A_BIST_BM(16'b0)
  );

  assign uo_out[0]   = (state != S_DONE);   // busy
  assign uo_out[1]   = done;
  assign uo_out[2]   = error;
  assign uo_out[3]   = done && !error;      // pass
  assign uo_out[7:4] = addr[8:5];

  assign uio_out = sram_dout[7:0];
  assign uio_oe  = 8'hFF;

  // Unused inputs (kept so lint does not warn about them)
  wire _unused = &{ena, ui_in[0], uio_in, 1'b0};

endmodule
