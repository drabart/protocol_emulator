/*
 * 16 x 16 PE16 register file.
 *
 * Two combinational read ports, one rising-edge write port.  All registers are
 * cleared by the asynchronous reset; the ISA only requires software to
 * initialize the registers it reads, so this reset can be removed later if
 * area matters.  The third read port is a debug/test hook.
 */

module register_block #(
  parameter int unsigned WIDTH = 16,
  parameter int unsigned SIZE  = 4      // address width; 1<<SIZE registers
) (
  input  logic              clk,
  input  logic              rst_n,

  input  logic              writeback_enable,
  input  logic [SIZE-1:0]   writeback_select,
  input  logic [WIDTH-1:0]  writeback_value,

  input  logic [SIZE-1:0]   register_select_a,
  input  logic [SIZE-1:0]   register_select_b,

  output logic [WIDTH-1:0]  register_a,
  output logic [WIDTH-1:0]  register_b,

  input  logic [SIZE-1:0]   debug_select,
  output logic [WIDTH-1:0]  debug_value
);

  localparam int unsigned DEPTH = 1 << SIZE;

  logic [WIDTH-1:0] registers [DEPTH-1:0];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int unsigned i = 0; i < DEPTH; i = i + 1) begin
        registers[i] <= '0;
      end
    end else if (writeback_enable) begin
      registers[writeback_select] <= writeback_value;
    end
  end

  assign register_a  = registers[register_select_a];
  assign register_b  = registers[register_select_b];
  assign debug_value = registers[debug_select];

endmodule
