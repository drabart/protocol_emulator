module fetch #(
    parameter ADDR_W = 10,
    parameter DATA_W = 16,
) (
    input rst_n,
    input clk,

    input pc_sel,
    input [ADDR_W-1:0] pc_target,

    output [DATA_W-1:0] instruction,
    output [ADDR_W-1:0] pc_next
);
    enum logic {
        SEL_PLUS,
        SEL_ALU
    } sel_enum;

    logic [ADDR_W-1:0] program_counter;
    logic [ADDR_W-1:0] address_fetch;

    wire [ADDR_W-1] pc_plus_1 = pc + 1'b1;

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

    always_comb begin : update_pc

    end

    always_ff @(posedge clk or negedge rst_n) begin : fetch_instruction
        if (!rst_n) begin
            pc <= 0;
        end
        else begin
            case (pc_sel)
                SEL_PLUS: pc <= pc_plus_1; 
                SEL_ALU: pc <= pc_target; 
            endcase
        end
    end


endmodule