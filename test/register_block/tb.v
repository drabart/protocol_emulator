`default_nettype none
`timescale 1ns / 1ps

/* Unit-test harness for src/cpu/decode/register_block.sv.
   Drives the register file directly; the cocotb test is in
   test_register_block.py.
*/
module tb ();

  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
  end

  reg         clk;
  reg         rst_n;

  reg         writeback_enable;
  reg  [3:0]  writeback_select;
  reg  [15:0] writeback_value;

  reg  [3:0]  register_select_a;
  reg  [3:0]  register_select_b;

  wire [15:0] register_a;
  wire [15:0] register_b;

  reg  [3:0]  debug_select;
  wire [15:0] debug_value;

  register_block #(
      .WIDTH(16),
      .SIZE (4)          // 4-bit address = 16 registers
  ) dut (
      .clk               (clk),
      .rst_n             (rst_n),
      .writeback_enable  (writeback_enable),
      .writeback_select  (writeback_select),
      .writeback_value   (writeback_value),
      .register_select_a (register_select_a),
      .register_select_b (register_select_b),
      .register_a        (register_a),
      .register_b        (register_b),
      .debug_select      (debug_select),
      .debug_value       (debug_value)
  );

endmodule
