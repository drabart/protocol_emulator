/*
 * Data-memory access.
 *
 * `ea` is the byte address produced by the execute-stage ALU.  The data SRAM
 * lives inside the data_memory wrapper.  It sees word address ea[9:1]; ea[0]
 * selects the byte lane for LB/SB.  Word accesses ignore ea[0], as required by
 * the ISA.
 */

module memory_access #(
  parameter int unsigned ADDR_W = 9
) (
  input  logic                clk,

  input  pe16_pkg::mem_size_t mem_size,
  input  logic                mem_read,
  input  logic                mem_write,
  input  pe16_pkg::word_t     ea,
  input  pe16_pkg::word_t     store_data,

  output pe16_pkg::word_t     load_value
);

  pe16_pkg::dmem_req_t dmem_req;
  logic [ADDR_W-1:0]   word_addr;
  logic                byte_lane;
  pe16_pkg::word_t     bit_mask;
  pe16_pkg::word_t     dmem_rdata;

  assign word_addr = ea[ADDR_W:1];
  assign byte_lane = ea[0];

  always_comb begin
    dmem_req.en    = mem_read | mem_write;
    dmem_req.we    = mem_write;
    dmem_req.re    = mem_read;
    dmem_req.addr  = word_addr;
    dmem_req.wdata = store_data;

    case (mem_size)
      pe16_pkg::MEM_BYTE: bit_mask = byte_lane ? 16'hFF00 : 16'h00FF;
      default:            bit_mask = 16'hFFFF;
    endcase

    dmem_req.bm = bit_mask;
  end

  always_comb begin
    case (mem_size)
      pe16_pkg::MEM_BYTE: begin
        load_value = byte_lane ? {8'h00, dmem_rdata[15:8]}
                               : {8'h00, dmem_rdata[7:0]};
      end
      default: begin
        load_value = dmem_rdata;
      end
    endcase
  end

  data_memory u_dmem (
    .clk   (clk),
    .req   (dmem_req),
    .rdata (dmem_rdata)
  );

endmodule
