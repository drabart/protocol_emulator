/*
 * Interface stub for the IHP SG13G2 1024x16 single-port SRAM hard macro.
 *
 * This module has no logic on purpose. It gives synthesis (and the macro
 * placer) the port list of the hard macro; the silicon comes from the GDS
 * referenced by MACROS in src/config.json. The behavioural model used in
 * simulation is a different file in the IHP-Open-PDK submodule
 * (ihp-sg13g2/libs.ref/sg13g2_sram/verilog/).
 *
 * See docs/SRAM.md.
 */

`default_nettype none

module RM_IHPSG13_1P_1024x16_c2_bm_bist (
    input  wire        A_CLK,
    input  wire        A_MEN,
    input  wire        A_WEN,
    input  wire        A_REN,
    input  wire [9:0]  A_ADDR,
    input  wire [15:0] A_DIN,
    input  wire        A_DLY,
    output wire [15:0] A_DOUT,
    input  wire [15:0] A_BM,
    input  wire        A_BIST_CLK,
    input  wire        A_BIST_EN,
    input  wire        A_BIST_MEN,
    input  wire        A_BIST_WEN,
    input  wire        A_BIST_REN,
    input  wire [9:0]  A_BIST_ADDR,
    input  wire [15:0] A_BIST_DIN,
    input  wire [15:0] A_BIST_BM
);

endmodule
