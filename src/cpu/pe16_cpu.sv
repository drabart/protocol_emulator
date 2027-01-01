/*
 * PE16 CPU top level.
 *
 * The instruction and data SRAM macros live inside the instruction_memory and
 * data_memory wrappers used by the fetch and memory-access stages.  The host
 * loader port is routed through to the instruction-memory mux.
 *
 * Timing: one cycle per ALU/branch/jump/store instruction, two cycles for a
 * load (issue + blocking writeback/fetch).  There is no branch prediction.
 */

module pe16_cpu #(
  parameter int unsigned REG_AW  = 4,
  parameter int unsigned IMEM_AW = 10,
  parameter int unsigned DMEM_AW = 9
) (
  input  logic              clk,
  input  logic              rst_n,

  // Host program loader, to be driven by the SPI interface later.
  input  logic              loader_en,
  input  logic              loader_we,
  input  logic              loader_re,
  input  logic [IMEM_AW-1:0] loader_addr,
  input  pe16_pkg::word_t    loader_wdata,
  output pe16_pkg::word_t    loader_rdata,

  output logic              halted,
  output logic              illegal,

  output logic [IMEM_AW-1:0] dbg_pc,
  output pe16_pkg::word_t    dbg_instruction,
  output pe16_pkg::state_t   dbg_state,

  input  logic [REG_AW-1:0]  dbg_reg_sel,
  output pe16_pkg::word_t    dbg_reg_val
);

  pe16_pkg::imem_req_t loader_req;

  pe16_pkg::word_t instruction;

  logic              fetch_req;
  logic              pc_write;
  logic [IMEM_AW-1:0] pc_next;

  logic              reg_write;
  logic [REG_AW-1:0] reg_write_addr;
  pe16_pkg::write_src_t reg_write_src;

  logic              flags_write;
  logic              mem_read;
  logic              mem_write;

  pe16_pkg::decoded_t decoded;
  pe16_pkg::flags_t   flags;
  pe16_pkg::flags_t   alu_flags;
  pe16_pkg::state_t   state;

  pe16_pkg::word_t pc_plus_1;
  pe16_pkg::word_t reg_a;
  pe16_pkg::word_t reg_b;
  pe16_pkg::word_t alu_result;
  pe16_pkg::word_t load_value;
  pe16_pkg::word_t reg_write_data;

  always_comb begin
    loader_req.en    = loader_en;
    loader_req.we    = loader_we;
    loader_req.re    = loader_re;
    loader_req.addr  = loader_addr;
    loader_req.wdata = loader_wdata;
    loader_req.bm    = '1;
  end

  fetch #(
    .ADDR_W(IMEM_AW)
  ) u_fetch (
    .clk        (clk),
    .rst_n      (rst_n),
    .load_sel   (loader_en),
    .fetch_req  (fetch_req),
    .pc_write   (pc_write),
    .pc_next    (pc_next),
    .load_req   (loader_req),
    .instruction(instruction),
    .load_rdata (loader_rdata),
    .pc_plus_1  (pc_plus_1),
    .pc         (dbg_pc)
  );

  decode #(
    .REG_AW(REG_AW)
  ) u_decode (
    .clk            (clk),
    .rst_n          (rst_n),
    .instruction    (instruction),
    .reg_write      (reg_write),
    .reg_write_addr (reg_write_addr),
    .reg_write_data (reg_write_data),
    .dbg_reg_sel    (dbg_reg_sel),
    .dbg_reg_val    (dbg_reg_val),
    .decoded        (decoded),
    .reg_a          (reg_a),
    .reg_b          (reg_b)
  );

  execute u_execute (
    .decoded   (decoded),
    .reg_a     (reg_a),
    .reg_b     (reg_b),
    .pc_plus_1 (pc_plus_1),
    .alu_result(alu_result),
    .alu_flags (alu_flags)
  );

  memory_access #(
    .ADDR_W(DMEM_AW)
  ) u_memory_access (
    .clk        (clk),
    .mem_size   (decoded.mem_size),
    .mem_read   (mem_read),
    .mem_write  (mem_write),
    .ea         (alu_result),
    .store_data (reg_a),
    .load_value (load_value)
  );

  cpu_control #(
    .REG_AW(REG_AW),
    .ADDR_W(IMEM_AW)
  ) u_control (
    .clk            (clk),
    .rst_n          (rst_n),
    .decoded        (decoded),
    .flags          (flags),
    .reg_a          (reg_a),
    .reg_b          (reg_b),
    .pc_plus_1      (pc_plus_1),
    .alu_result     (alu_result),
    .fetch_req      (fetch_req),
    .pc_write       (pc_write),
    .pc_next        (pc_next),
    .reg_write      (reg_write),
    .reg_write_addr (reg_write_addr),
    .reg_write_src  (reg_write_src),
    .flags_write    (flags_write),
    .mem_read       (mem_read),
    .mem_write      (mem_write),
    .halted         (halted),
    .illegal        (illegal),
    .state          (state)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      flags <= '0;
    end else if (flags_write) begin
      flags <= alu_flags;
    end
  end

  always_comb begin
    case (reg_write_src)
      pe16_pkg::WRITE_ALU:  reg_write_data = alu_result;
      pe16_pkg::WRITE_LOAD: reg_write_data = load_value;
      pe16_pkg::WRITE_PC1:  reg_write_data = pc_plus_1;
      default:              reg_write_data = alu_result;
    endcase
  end

  assign dbg_instruction = instruction;
  assign dbg_state       = state;

endmodule
