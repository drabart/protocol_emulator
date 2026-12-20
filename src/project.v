/*
 * Copyright (c) 2024 Your Name
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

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

  reg [3:0] counter_read;
  reg [3:0] counter_write;

  wire [7:0] register_b_unused;

  register_block #(
      .WIDTH(8),
      .SIZE (4)
  ) registers (
      .clk              (clk),
      .rst_n            (rst_n),

      .writeback_enable (1'b1),
      .writeback_select (counter_write),
      .writeback_value  (ui_in),

      .register_select_a(counter_read),
      .register_select_b(4'd0),

      .register_a       (uo_out),
      .register_b       (register_b_unused)
  );

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      counter_read  <= 4'd0;
      counter_write <= 4'd3;
    end else begin
      counter_read  <= counter_read  + 4'd1;
      counter_write <= counter_write + 4'd1;
    end
  end

  assign uio_out = 8'h00;
  assign uio_oe  = 8'h00;

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, uio_in, register_b_unused, 1'b0};

endmodule
