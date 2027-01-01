`timescale 1ns/1ps

module tb_cpu;
  logic        clk;
  logic        rst_n;

  logic        loader_en;
  logic        loader_we;
  logic        loader_re;
  logic [9:0]  loader_addr;
  logic [15:0] loader_wdata;
  logic [15:0] loader_rdata;

  logic        halted;
  logic        illegal;
  logic [9:0]  dbg_pc;
  logic [15:0] dbg_instruction;
  pe16_pkg::state_t dbg_state;
  logic [3:0]  dbg_reg_sel;
  logic [15:0] dbg_reg_val;

  pe16_cpu #(
    .REG_AW (4),
    .IMEM_AW(10),
    .DMEM_AW(9)
  ) dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .loader_en      (loader_en),
    .loader_we      (loader_we),
    .loader_re      (loader_re),
    .loader_addr    (loader_addr),
    .loader_wdata   (loader_wdata),
    .loader_rdata   (loader_rdata),
    .halted         (halted),
    .illegal        (illegal),
    .dbg_pc         (dbg_pc),
    .dbg_instruction(dbg_instruction),
    .dbg_state      (dbg_state),
    .dbg_reg_sel    (dbg_reg_sel),
    .dbg_reg_val    (dbg_reg_val)
  );

  initial begin
    clk = 1'b0;
    forever #10 clk = ~clk;
  end

endmodule
