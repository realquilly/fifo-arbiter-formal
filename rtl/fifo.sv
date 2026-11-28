// Synchronous FIFO with first-word fall-through output.
//
// - dout shows the oldest entry whenever empty is low.
// - A write while full and a read while empty are ignored.
// - When full, a simultaneous read and write performs only the read.
module fifo #(
  parameter int WIDTH = 8,
  parameter int DEPTH = 4  // must be a power of two, at least 2
) (
  input  logic             clk,
  input  logic             rst,    // synchronous, active high
  input  logic             wr_en,
  input  logic [WIDTH-1:0] din,
  input  logic             rd_en,
  output logic [WIDTH-1:0] dout,
  output logic             full,
  output logic             empty
);
  localparam int AW = $clog2(DEPTH);

  logic [WIDTH-1:0] mem [0:DEPTH-1];

  // One extra pointer bit distinguishes full (MSBs differ) from empty (equal).
  logic [AW:0] wr_ptr, rd_ptr;

  logic do_wr, do_rd;

`ifdef FIFO_BUG
  // Planted bug: the full check is missing, so a write while full
  // overwrites the oldest entry and the pointers overrun.
  assign do_wr = wr_en;
`else
  assign do_wr = wr_en && !full;
`endif
  assign do_rd = rd_en && !empty;

  always_ff @(posedge clk) begin
    if (rst) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
    end else begin
      if (do_wr) begin
        mem[wr_ptr[AW-1:0]] <= din;
        wr_ptr <= wr_ptr + 1'b1;
      end
      if (do_rd)
        rd_ptr <= rd_ptr + 1'b1;
    end
  end

  assign empty = (wr_ptr == rd_ptr);
  assign full  = (wr_ptr[AW] != rd_ptr[AW]) && (wr_ptr[AW-1:0] == rd_ptr[AW-1:0]);
  assign dout  = mem[rd_ptr[AW-1:0]];

`ifdef FORMAL
  `include "fifo_props.svh"
`endif
endmodule
