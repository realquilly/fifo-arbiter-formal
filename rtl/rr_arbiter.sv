// Round-robin arbiter.
//
// - At most one grant per cycle, only to a requester that is asking.
// - Work conserving: if anyone requests, someone is granted.
// - After requester i is granted, priority moves to i+1 (wrapping), so a
//   held request waits at most N-1 cycles.
module rr_arbiter #(
  parameter int N = 4  // number of requesters, at least 2
) (
  input  logic         clk,
  input  logic         rst,  // synchronous, active high
  input  logic [N-1:0] req,
  output logic [N-1:0] gnt
);
  // One-hot: the requester with highest priority this cycle.
  logic [N-1:0] prio;

  // Find the first request at or above prio, wrapping round.
  // Doubling req turns the wrap into a plain "lowest set bit at or above
  // prio" search, which x & ~(x - prio) does in one step.
  logic [2*N-1:0] dreq, dgnt;
  assign dreq = {req, req};
  assign dgnt = dreq & ~(dreq - {{N{1'b0}}, prio});
`ifdef ARB_BUG
  // Planted bug: the wrapped half of the search is dropped, so requesters
  // below prio are skipped, and the arbiter can sit idle while one waits.
  assign gnt  = dgnt[N-1:0];
`else
  assign gnt  = dgnt[N-1:0] | dgnt[2*N-1:N];
`endif

  always_ff @(posedge clk) begin
    if (rst)
      prio <= {{(N-1){1'b0}}, 1'b1};
    else if (|gnt)
      prio <= {gnt[N-2:0], gnt[N-1]};  // rotate left: granted index + 1
  end

`ifdef FORMAL
  `include "rr_arbiter_props.svh"
`endif
endmodule
