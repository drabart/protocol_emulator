/*
 * Data memory: 512 x 16 single-port SRAM (1 KiB).
 *
 * CPU byte addresses are mapped onto it as:
 *   word address = address[9:1]
 *   byte lane    = address[0]
 * The byte lane is carried by the write bit mask (A_BM) and is selected on
 * read by the memory_access module.
 */

module data_memory (
  input  logic              clk,
  input  pe16_pkg::dmem_req_t req,
  output pe16_pkg::word_t     rdata
);

  pe16_pkg::word_t sram_dout;

  assign rdata = sram_dout;

  RM_IHPSG13_1P_512x16_c2_bm_bist sram_data (
    .A_CLK      (clk),
    .A_MEN      (req.en),
    .A_WEN      (req.we),
    .A_REN      (req.re),
    .A_ADDR     (req.addr),
    .A_DIN      (req.wdata),
    .A_DOUT     (sram_dout),
    .A_BM       (req.bm),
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
