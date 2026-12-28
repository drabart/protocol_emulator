module instruction_memory #(
    parameter ADDR_W = 10,
    parameter DATA_W = 16,
) (
    input clk,
    input rst_n,
    
    input read_enable,
    input write_enable,
    input [ADDR_W-1:0] address,
    input [DATA_W-1:0] value_in,

    output [DATA_W-1:0] value_out,
);
    always_comb begin
        assert (!(read_enable && write_enable))
        else $error("read_enable and write_enable cannot both be 1");
    end
 
    RM_IHPSG13_1P_1024x16_c2_bm_bist sram_data (
      .A_CLK(clk),
      .A_MEN(1'b1),
      .A_WEN(mem_wen),
      .A_REN(mem_ren),
      .A_ADDR(mem_addr),
      .A_DIN(mem_din),
      .A_DOUT(value_out),
      .A_BM(DATA_W'hFFFF),
      .A_DLY(1'b1),

      .A_BIST_CLK(1'b0),
      .A_BIST_EN(1'b0),
      .A_BIST_MEN(1'b0),
      .A_BIST_WEN(1'b0),
      .A_BIST_REN(1'b0),
      .A_BIST_ADDR(ADDR_W'h0),
      .A_BIST_DIN(DATA_W'h0),
      .A_BIST_BM(DATA_W'h0)
    );

endmodule
