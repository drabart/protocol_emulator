/*
 * PE16 shared types and constants.
 *
 * The package holds the enums and packed structs used by the CPU modules.
 * Yosys supports package-qualified types and functions but not `import pkg::*`
 * inside a module, so every module uses explicit `pe16_pkg::` names.
 */

package pe16_pkg;

  localparam int unsigned XLEN    = 16;
  localparam int unsigned BYTE_W  = 8;
  localparam int unsigned REG_AW  = 4;
  localparam int unsigned IMEM_AW = 10;
  localparam int unsigned DMEM_AW = 9;

  // PE16 data types.  `word` is the 16-bit machine word; `byte` is the
  // 8-bit lane used by LB/SB and the immediate fields.
  typedef logic [XLEN-1:0]   word_t;
  typedef logic [BYTE_W-1:0] byte_t;

  // Primary opcode, instruction[15:12].
  typedef enum logic [3:0] {
    OP_ALU  = 4'h0,
    OP_ADDI = 4'h1,
    OP_ORI  = 4'h2,
    OP_MOVI = 4'h3,
    OP_MOVH = 4'h4,
    OP_LW   = 4'h8,
    OP_LB   = 4'h9,
    OP_SW   = 4'hA,
    OP_SB   = 4'hB,
    OP_BCC  = 4'hC,
    OP_JMP  = 4'hD,
    OP_CALL = 4'hE,
    OP_CTRL = 4'hF
  } opcode_t;

  // ALU function field for opcode 0x0.
  typedef enum logic [3:0] {
    ALU_ADD = 4'd0,
    ALU_SUB = 4'd1,
    ALU_AND = 4'd2,
    ALU_OR  = 4'd3,
    ALU_XOR = 4'd4,
    ALU_MOV = 4'd5,
    ALU_CMP = 4'd6
  } alu_op_t;

  // First ALU operand.
  typedef enum logic [1:0] {
    ALU_A_REG_A = 2'd0,
    ALU_A_REG_B = 2'd1,
    ALU_A_PC    = 2'd2
  } alu_a_sel_t;

  // Second ALU operand.
  typedef enum logic {
    ALU_B_REG = 1'b0,
    ALU_B_IMM = 1'b1
  } alu_b_sel_t;

  // Branch condition, instruction[11:8] for opcode 0xC.
  typedef enum logic [3:0] {
    COND_EQ = 4'd0,  // Z
    COND_NE = 4'd1,  // !Z
    COND_CS = 4'd2,  // C
    COND_CC = 4'd3,  // !C
    COND_MI = 4'd4,  // N
    COND_PL = 4'd5,  // !N
    COND_GE = 4'd6,  // N == V
    COND_LT = 4'd7   // N != V
  } cond_t;

  // System/control sub-op, instruction[11:8] for opcode 0xF.
  typedef enum logic [3:0] {
    SYS_JR   = 4'd0,
    SYS_RET  = 4'd1,
    SYS_HALT = 4'd2,
    SYS_NOP  = 4'd3
  } sys_op_t;

  // Data access size.
  typedef enum logic {
    MEM_WORD = 1'b0,
    MEM_BYTE = 1'b1
  } mem_size_t;

  // Control-unit state.
  typedef enum logic [1:0] {
    ST_CPU_INITIAL_FETCH = 2'd0,
    ST_CPU_RUNNING  = 2'd1,
    ST_CPU_WAIT_FOR_LOAD  = 2'd2,
    ST_CPU_HALT  = 2'd3
  } state_t;

  // Register-file write-data source.
  typedef enum logic [1:0] {
    WRITE_ALU  = 2'd0,
    WRITE_LOAD = 2'd1,
    WRITE_PC1  = 2'd2
  } write_src_t;

  typedef struct packed {
    logic z;
    logic n;
    logic c;
    logic v;
  } flags_t;

  // Instruction-memory request bundle.
  typedef struct packed {
    logic               en;
    logic               we;
    logic               re;
    logic [IMEM_AW-1:0] addr;
    word_t              wdata;
    word_t              bm;
  } imem_req_t;

  // Data-memory request bundle.
  typedef struct packed {
    logic               en;
    logic               we;
    logic               re;
    logic [DMEM_AW-1:0] addr;
    word_t              wdata;
    word_t              bm;
  } dmem_req_t;

  // Everything the decode stage extracts from one instruction.
  typedef struct packed {
    opcode_t   opcode;
    alu_op_t   alu_op;
    alu_a_sel_t a_sel;
    alu_b_sel_t b_sel;
    cond_t     cond;
    sys_op_t   sys_op;
    mem_size_t mem_size;
    logic [REG_AW-1:0] ra;
    logic [REG_AW-1:0] rb;
    word_t             imm;
    logic [11:0]       addr12;
    logic              reg_write;
    logic              flags_write;
    logic              mem_read;
    logic              mem_write;
    logic              illegal;
  } decoded_t;

  // Sign-extend an 8-bit immediate.
  function automatic word_t sext8(input byte_t value);
    sext8 = {{(XLEN-BYTE_W){value[BYTE_W-1]}}, value};
  endfunction

  // Sign-extend a 4-bit offset.
  function automatic word_t sext4(input logic [3:0] value);
    sext4 = {{(XLEN-4){value[3]}}, value};
  endfunction

  // Zero-extend an 8-bit immediate.
  function automatic word_t zext8(input byte_t value);
    zext8 = {{(XLEN-BYTE_W){1'b0}}, value};
  endfunction

  // Branch decision, used by the control unit.  Numeric case items keep the
  // function portable across Yosys and Icarus package scoping rules.
  function automatic logic branch_taken(input cond_t cond, input flags_t flags);
    case (cond)
      4'd0: branch_taken = flags.z;                 // EQ
      4'd1: branch_taken = ~flags.z;                // NE
      4'd2: branch_taken = flags.c;                 // CS
      4'd3: branch_taken = ~flags.c;                // CC
      4'd4: branch_taken = flags.n;                 // MI
      4'd5: branch_taken = ~flags.n;                // PL
      4'd6: branch_taken = (flags.n == flags.v);    // GE
      4'd7: branch_taken = (flags.n != flags.v);    // LT
      default: branch_taken = 1'b0;
    endcase
  endfunction

endpackage
