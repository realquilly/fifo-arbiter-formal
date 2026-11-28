// Formal properties for rr_arbiter, included inside the module under `ifdef FORMAL.

logic f_past_valid = 1'b0;
always_ff @(posedge clk) f_past_valid <= 1'b1;

// ---------------------------------------------------------------- assumptions

always_comb if (!f_past_valid) asm_start_in_reset: assume (rst);

// A requester keeps asking until it is granted. Without this, "every request
// is eventually granted" is meaningless: a request could vanish first.
always_ff @(posedge clk) if (f_past_valid && !$past(rst))
  for (int i = 0; i < N; i++)
    if ($past(req[i] && !gnt[i]))
      asm_req_held: assume (req[i]);

// ---------------------------------------------------------------- safety

always_comb if (f_past_valid && !rst) begin
  ast_gnt_onehot0:     assert ((gnt & (gnt - 1'b1)) == '0);  // at most one grant
  ast_gnt_needs_req:   assert ((gnt & ~req) == '0);          // no grant without a request
  ast_work_conserving: assert ((|req) == (|gnt));            // no idle cycle while someone waits
  ast_prio_onehot:     assert (prio != '0 && (prio & (prio - 1'b1)) == '0);
end

// ---------------------------------------------------------------- fairness

// Cycles each requester has been waiting (requesting, not granted).
localparam int WW = $clog2(N) + 1;
logic [WW-1:0] f_wait [0:N-1];

always_ff @(posedge clk)
  for (int i = 0; i < N; i++)
    if (rst || !req[i] || gnt[i]) f_wait[i] <= '0;
    else                          f_wait[i] <= f_wait[i] + 1'b1;

// Distance from the priority holder to requester i, going upwards and
// wrapping: 0 means i holds priority, N-1 means i is last in line.
function automatic logic [WW-1:0] f_dist(input logic [N-1:0] p, input int i);
  f_dist = '0;
  for (int k = 0; k < N; k++)
    if (p[k]) f_dist = WW'((i - k + N) % N);
endfunction

always_comb if (f_past_valid && !rst)
  for (int i = 0; i < N; i++) begin
    // The fairness bound: nobody waits N cycles or more.
    ast_bounded_wait: assert (f_wait[i] <= N - 1);
    // Inductive strengthening: every cycle a requester waits, priority moves
    // at least one step closer to it, so wait + distance never exceeds N-1.
    if (req[i])
      ast_wait_vs_prio: assert (f_wait[i] + f_dist(prio, i) <= N - 1);
  end

// ---------------------------------------------------------------- covers

always_comb if (f_past_valid && !rst) begin
  cov_all_request: cover (&req);
  cov_max_wait:    cover (f_wait[0] == N - 1);
  for (int i = 0; i < N; i++)
    cov_grant: cover (gnt[i]);
end
