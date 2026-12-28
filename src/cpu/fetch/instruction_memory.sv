/*
 * Instruction memory: 1024 x 16 single-port SRAM.
 *
 * The host program loader and the CPU fetch unit share the one physical port.
 * `load_sel` must be asserted while the loader owns the memory; the CPU is
 * expected to be held in reset or halted during loading.
 */

module instruction_memory #(
  parameter int unsigned ADDR_W = 10
) (
  input  logic              clk,
  input  logic              load_sel,
  input  pe16_pkg::imem_req_t cpu_req,
  input  pe16_pkg::imem_req_t load_req,
  output pe16_pkg::word_t     cpu_rdata,
  output pe16_pkg::word_t     load_rdata
);

  logic              en;
  logic              we;
  logic              re;
  logic [ADDR_W-1:0] addr;
  pe16_pkg::word_t   wdata;
  pe16_pkg::word_t   bm;
  pe16_pkg::word_t   sram_dout;

  always_comb begin
    if (load_sel) begin
      en    = load_req.en;
      we    = load_req.we;
      re    = load_req.re;
      addr  = load_req.addr;
      wdata = load_req.wdata;
      bm    = load_req.bm;
    end else begin
      en    = cpu_req.en;
      we    = cpu_req.we;
      re    = cpu_req.re;
      addr  = cpu_req.addr;
      wdata = cpu_req.wdata;
      bm    = cpu_req.bm;
    end
  end

  assign cpu_rdata  = sram_dout;
  assign load_rdata = sram_dout;

  RM_IHPSG13_1P_1024x16_c2_bm_bist sram_prog (
    .A_CLK      (clk),
    .A_MEN      (en),
    .A_WEN      (we),
    .A_REN      (re),
    .A_ADDR     (addr),
    .A_DIN      (wdata),
    .A_DOUT     (sram_dout),
    .A_BM       (bm),
    .A_DLY      (1'b1),

    .A_BIST_CLK (1'b0),
    .A_BIST_EN  (1'b0),
    .A_BIST_MEN (1'b0),
    .A_BIST_WEN (1'b0),
    .A_BIST_REN (1'b0),
    .A_BIST_ADDR('0),
    .A_BIST_DIN ('0),
    .A_BIST_BM  ('0)
  );

endmodule
