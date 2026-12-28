/*
 * Tiny Tapeout top: PE16 CPU.
 *
 * The instruction and data SRAM macros are instantiated inside the
 * instruction_memory and data_memory wrappers used by the CPU, so this top
 * only wires the host loader, status, and debug pins.
 *
 * Bring-up loader (parallel, byte-wide):
 *   ui_in[7:0]   = data byte
 *   uio_in[0]    = latch address low byte
 *   uio_in[1]    = latch address high bits [1:0]
 *   uio_in[2]    = latch instruction low byte
 *   uio_in[3]    = write instruction (ui_in is the high byte)
 *   uio_in[4]    = load mode: holds the CPU in reset while loading
 *
 * After load_mode is released:
 *   uo_out[0]    = halted
 *   uo_out[1]    = illegal
 *   uo_out[3:2]  = CPU state
 *   uo_out[7:4]  = PC[3:0]
 *   uio_oe       = 8'hFF
 *   uio_out[7:0] = selected register byte
 *                  (ui_in[3:0] = register, ui_in[4] = 0 low / 1 high)
 */

`default_nettype none

module tt_um_drabart_protocol_emulator (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

  localparam int unsigned REG_AW  = 4;
  localparam int unsigned IMEM_AW = 10;
  localparam int unsigned DMEM_AW = 9;

  logic               load_mode;
  logic               cpu_rst_n;

  logic [7:0]         addr_lo;
  logic [1:0]         addr_hi;
  logic [7:0]         data_lo;
  logic [IMEM_AW-1:0] loader_addr;
  pe16_pkg::word_t    loader_wdata;
  pe16_pkg::word_t    loader_rdata;

  logic               halted;
  logic               illegal;
  logic [IMEM_AW-1:0] dbg_pc;
  pe16_pkg::state_t   dbg_state;
  pe16_pkg::word_t    dbg_reg_val;

  assign load_mode = uio_in[4];
  assign cpu_rst_n = rst_n & ~load_mode;

  // Loader byte latches.  They are held only by the external reset, not by
  // load_mode, so the host can reset, enter load mode, and write the program.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      addr_lo <= '0;
      addr_hi <= '0;
      data_lo <= '0;
    end else if (load_mode) begin
      if (uio_in[0]) addr_lo <= ui_in;
      if (uio_in[1]) addr_hi <= ui_in[1:0];
      if (uio_in[2]) data_lo <= ui_in;
    end
  end

  assign loader_addr  = {addr_hi, addr_lo};
  assign loader_wdata = {ui_in, data_lo};

  pe16_cpu #(
    .REG_AW (REG_AW),
    .IMEM_AW(IMEM_AW),
    .DMEM_AW(DMEM_AW)
  ) u_cpu (
    .clk            (clk),
    .rst_n          (cpu_rst_n),
    .loader_en      (load_mode),
    .loader_we      (load_mode & uio_in[3]),
    .loader_re      (1'b0),
    .loader_addr    (loader_addr),
    .loader_wdata   (loader_wdata),
    .loader_rdata   (loader_rdata),
    .halted         (halted),
    .illegal        (illegal),
    .dbg_pc         (dbg_pc),
    .dbg_instruction(),
    .dbg_state      (dbg_state),
    .dbg_reg_sel    (ui_in[3:0]),
    .dbg_reg_val    (dbg_reg_val)
  );

  assign uo_out[0]   = halted;
  assign uo_out[1]   = illegal;
  assign uo_out[3:2] = dbg_state;
  assign uo_out[7:4] = dbg_pc[3:0];

  assign uio_oe  = load_mode ? 8'h00 : 8'hFF;
  assign uio_out = load_mode ? 8'h00 :
                   (ui_in[4] ? dbg_reg_val[15:8] : dbg_reg_val[7:0]);

  wire _unused = &{ena, uio_in[7:5], loader_rdata, 1'b0};

endmodule
