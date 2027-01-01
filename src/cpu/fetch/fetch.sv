/*
 * Fetch stage: program counter plus instruction memory.
 *
 * The instruction SRAM lives inside the instruction_memory wrapper.  During
 * ST_CPU_RUNNING the current instruction is decoded from `instruction`, while
 * `pc_next` is presented to the SRAM; at the edge the next word is fetched and
 * the PC moves to that address.  A load suppresses the fetch for its issue
 * cycle, so the CPU blocks completely for the second load cycle.
 *
 * During ST_CPU_RUNNING, `pc` is the address of the instruction on `instruction`, and
 * `pc_plus_1` is that instruction's architectural PC+1.
 */

module fetch #(
  parameter int unsigned ADDR_W = 10
) (
  input  logic              clk,
  input  logic              rst_n,

  input  logic              load_sel,
  input  logic              fetch_req,
  input  logic              pc_write,
  input  logic [ADDR_W-1:0] pc_next,

  input  pe16_pkg::imem_req_t load_req,
  output pe16_pkg::word_t     instruction,
  output pe16_pkg::word_t     load_rdata,
  output pe16_pkg::word_t     pc_plus_1,
  output logic [ADDR_W-1:0]   pc
);

  logic [ADDR_W-1:0] pc_q;
  pe16_pkg::imem_req_t imem_req;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc_q <= '0;
    end else if (pc_write) begin
      pc_q <= pc_next;
    end
  end

  always_comb begin
    imem_req.en    = 1'b1;
    imem_req.we    = 1'b0;
    imem_req.re    = fetch_req;
    imem_req.addr  = pc_next;
    imem_req.wdata = '0;
    imem_req.bm    = '1;
  end

  assign pc        = pc_q;
  assign pc_plus_1 = {{(pe16_pkg::XLEN-ADDR_W){1'b0}}, pc_q + 1'b1};

  instruction_memory #(
    .ADDR_W(ADDR_W)
  ) u_imem (
    .clk        (clk),
    .load_sel   (load_sel),
    .cpu_req    (imem_req),
    .load_req   (load_req),
    .cpu_rdata  (instruction),
    .load_rdata (load_rdata)
  );

endmodule
