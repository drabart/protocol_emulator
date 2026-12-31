/*
 * PE16 control unit.
 *
 * One instruction per cycle, with the instruction SRAM output register acting
 * as the instruction register:
 *
 *   ST_CPU_INITIAL_FETCH  startup only: present address 0, then execute the first word
 *   ST_CPU_RUNNING   decode/execute the word currently on `instruction`; the next
 *             fetch address is selected in the same cycle, so ALU, branch,
 *             jump and store instructions retire in one cycle
 *   ST_CPU_WAIT_FOR_LOAD   a load blocks the CPU completely for its second cycle: write
 *             the data back and fetch the following instruction
 *   ST_CPU_HALT   PC frozen, halted asserted
 *
 * Branches are resolved combinationally in ST_CPU_RUNNING: there is no prediction and
 * no delay slot.  The address fetched on a taken branch is the target itself.
 *
 * During ST_CPU_RUNNING, fetch.pc is the address of the instruction on `instruction`,
 * and `pc_plus_1` is its architectural PC+1.
 */

module cpu_control #(
  parameter int unsigned REG_AW = 4,
  parameter int unsigned ADDR_W = 10
) (
  input  logic              clk,
  input  logic              rst_n,

  input  pe16_pkg::decoded_t decoded,
  input  pe16_pkg::flags_t   flags,
  input  pe16_pkg::word_t    reg_a,
  input  pe16_pkg::word_t    reg_b,
  input  pe16_pkg::word_t    pc_plus_1,
  input  pe16_pkg::word_t    alu_result,

  output logic              fetch_req,
  output logic              pc_write,
  output logic [ADDR_W-1:0] pc_next,

  output logic              reg_write,
  output logic [REG_AW-1:0] reg_write_addr,
  output pe16_pkg::write_src_t reg_write_src,

  output logic              flags_write,

  output logic              mem_read,
  output logic              mem_write,

  output logic              halted,
  output logic              illegal,
  output pe16_pkg::state_t  state
);

  pe16_pkg::state_t state_q;
  pe16_pkg::state_t state_d;
  logic             halted_q;
  logic             halted_d;
  logic             illegal_q;
  logic             illegal_d;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q   <= pe16_pkg::ST_CPU_INITIAL_FETCH;
      halted_q  <= 1'b0;
      illegal_q <= 1'b0;
    end else begin
      state_q   <= state_d;
      halted_q  <= halted_d;
      illegal_q <= illegal_d;
    end
  end

  always_comb begin
    state_d        = state_q;
    halted_d       = halted_q;
    illegal_d      = illegal_q;

    fetch_req      = 1'b0;
    pc_write       = 1'b0;
    pc_next        = '0;

    reg_write      = 1'b0;
    reg_write_addr = '0;
    reg_write_src  = pe16_pkg::WRITE_ALU;

    flags_write    = 1'b0;
    mem_read       = 1'b0;
    mem_write      = 1'b0;

    case (state_q)
      pe16_pkg::ST_CPU_INITIAL_FETCH: begin
        // Startup fetch of instruction 0.  PC is already reset to 0.
        fetch_req = 1'b1;
        pc_next   = '0;
        state_d   = pe16_pkg::ST_CPU_RUNNING;
      end

      pe16_pkg::ST_CPU_RUNNING: begin
        if (decoded.illegal) begin
          illegal_d = 1'b1;
          halted_d  = 1'b1;
          state_d   = pe16_pkg::ST_CPU_HALT;
        end else begin
          case (decoded.opcode)
            pe16_pkg::OP_ALU,
            pe16_pkg::OP_ADDI,
            pe16_pkg::OP_ORI,
            pe16_pkg::OP_MOVI,
            pe16_pkg::OP_MOVH: begin
              reg_write      = decoded.reg_write;
              reg_write_addr = decoded.ra;
              reg_write_src  = pe16_pkg::WRITE_ALU;
              flags_write    = decoded.flags_write;
              fetch_req      = 1'b1;
              pc_write       = 1'b1;
              pc_next        = pc_plus_1[ADDR_W-1:0];
              state_d        = pe16_pkg::ST_CPU_RUNNING;
            end

            pe16_pkg::OP_LW,
            pe16_pkg::OP_LB: begin
              // Issue the data address.  Do not fetch: the whole CPU blocks
              // for the load's second cycle.
              mem_read = 1'b1;
              state_d  = pe16_pkg::ST_CPU_WAIT_FOR_LOAD;
            end

            pe16_pkg::OP_SW,
            pe16_pkg::OP_SB: begin
              mem_write = 1'b1;
              fetch_req = 1'b1;
              pc_write  = 1'b1;
              pc_next   = pc_plus_1[ADDR_W-1:0];
              state_d   = pe16_pkg::ST_CPU_RUNNING;
            end

            pe16_pkg::OP_BCC: begin
              fetch_req = 1'b1;
              pc_write  = 1'b1;
              if (pe16_pkg::branch_taken(decoded.cond, flags)) begin
                pc_next = alu_result[ADDR_W-1:0];
              end else begin
                pc_next = pc_plus_1[ADDR_W-1:0];
              end
              state_d = pe16_pkg::ST_CPU_RUNNING;
            end

            pe16_pkg::OP_JMP: begin
              fetch_req = 1'b1;
              pc_write  = 1'b1;
              pc_next   = decoded.addr12[ADDR_W-1:0];
              state_d   = pe16_pkg::ST_CPU_RUNNING;
            end

            pe16_pkg::OP_CALL: begin
              fetch_req      = 1'b1;
              pc_write       = 1'b1;
              pc_next        = decoded.addr12[ADDR_W-1:0];
              reg_write      = 1'b1;
              reg_write_addr = 4'd14;
              reg_write_src  = pe16_pkg::WRITE_PC1;
              state_d        = pe16_pkg::ST_CPU_RUNNING;
            end

            pe16_pkg::OP_CTRL: begin
              case (decoded.sys_op)
                pe16_pkg::SYS_JR: begin
                  fetch_req = 1'b1;
                  pc_write  = 1'b1;
                  pc_next   = reg_b[ADDR_W-1:0];
                  state_d   = pe16_pkg::ST_CPU_RUNNING;
                end
                pe16_pkg::SYS_RET: begin
                  fetch_req = 1'b1;
                  pc_write  = 1'b1;
                  pc_next   = reg_a[ADDR_W-1:0];
                  state_d   = pe16_pkg::ST_CPU_RUNNING;
                end
                pe16_pkg::SYS_HALT: begin
                  halted_d = 1'b1;
                  state_d  = pe16_pkg::ST_CPU_HALT;
                end
                pe16_pkg::SYS_NOP: begin
                  fetch_req = 1'b1;
                  pc_write  = 1'b1;
                  pc_next   = pc_plus_1[ADDR_W-1:0];
                  state_d   = pe16_pkg::ST_CPU_RUNNING;
                end
                default: begin
                  illegal_d = 1'b1;
                  halted_d  = 1'b1;
                  state_d   = pe16_pkg::ST_CPU_HALT;
                end
              endcase
            end

            default: begin
              illegal_d = 1'b1;
              halted_d  = 1'b1;
              state_d   = pe16_pkg::ST_CPU_HALT;
            end
          endcase
        end
      end

      pe16_pkg::ST_CPU_WAIT_FOR_LOAD: begin
        reg_write      = 1'b1;
        reg_write_addr = decoded.ra;
        reg_write_src  = pe16_pkg::WRITE_LOAD;
        fetch_req      = 1'b1;
        pc_write       = 1'b1;
        pc_next        = pc_plus_1[ADDR_W-1:0];
        state_d        = pe16_pkg::ST_CPU_RUNNING;
      end

      pe16_pkg::ST_CPU_HALT: begin
        halted_d = 1'b1;
        state_d  = pe16_pkg::ST_CPU_HALT;
      end

      default: begin
        state_d = pe16_pkg::ST_CPU_INITIAL_FETCH;
      end
    endcase
  end

  assign halted = halted_q;
  assign illegal = illegal_q;
  assign state   = state_q;

endmodule
