// Formal properties for fifo, included inside the module under `ifdef FORMAL.
// Open-source Yosys has no `bind`, so the properties live in the module scope
// and can see internal state (pointers, memory) directly.

logic f_past_valid = 1'b0;
always_ff @(posedge clk) f_past_valid <= 1'b1;

// ---------------------------------------------------------------- assumptions

// The design starts in reset. No other constraints: every input sequence,
// including writes while full and reads while empty, must be handled.
always_comb if (!f_past_valid) asm_start_in_reset: assume (rst);

// ---------------------------------------------------------------- spec model

// Number of stored entries, and which requests the spec says must be accepted.
// These come from the outputs, not from do_wr/do_rd, so a bug in the
// accept logic is caught rather than copied.
logic [AW:0] f_count;
logic        f_wr_ok, f_rd_ok;
assign f_count = wr_ptr - rd_ptr;
assign f_wr_ok = wr_en && !full;
assign f_rd_ok = rd_en && !empty;

// ---------------------------------------------------------------- flags and count

always_comb if (f_past_valid) begin
  ast_count_bound: assert (f_count <= DEPTH);
  ast_empty_flag:  assert (empty == (f_count == 0));
  ast_full_flag:   assert (full  == (f_count == DEPTH));
end

always_ff @(posedge clk) if (f_past_valid) begin
  if ($past(rst))
    ast_reset_empty: assert (empty && !full);
  else
    ast_count_next: assert (f_count == $past(f_count) + $past(f_wr_ok) - $past(f_rd_ok));
end

// ---------------------------------------------------------------- data integrity

// Track one write the solver picks freely. Because the pick is arbitrary,
// proving it comes out correctly proves it for every write.
(* anyseq *) logic f_pick;
logic             f_tracking;
logic [WIDTH-1:0] f_data;   // value of the tracked entry
logic [AW:0]      f_ahead;  // entries in front of it

always_ff @(posedge clk) begin
  if (rst) begin
    f_tracking <= 1'b0;
  end else if (!f_tracking) begin
    if (f_wr_ok && f_pick) begin
      f_tracking <= 1'b1;
      f_data     <= din;
      f_ahead    <= f_count - f_rd_ok;
    end
  end else if (f_rd_ok) begin
    if (f_ahead == 0) f_tracking <= 1'b0;  // tracked entry was just read
    else              f_ahead    <= f_ahead - 1'b1;
  end
end

always_comb if (f_past_valid && !rst && f_tracking) begin
  // Invariants that make the proof inductive: the entry is still stored,
  // in the slot its position implies, with its original value.
  ast_tracked_in_fifo: assert (f_ahead < f_count);
  ast_tracked_in_mem:  assert (mem[rd_ptr[AW-1:0] + f_ahead[AW-1:0]] == f_data);
  // The actual end-to-end check: when it reaches the head, it is what comes out.
  if (f_ahead == 0)
    ast_dout_matches: assert (!empty && dout == f_data);
end

// ---------------------------------------------------------------- covers

always_ff @(posedge clk) if (f_past_valid && !rst) begin
  cov_full:              cover (full);
  cov_write_while_full:  cover (full && wr_en);
  cov_read_write_both:   cover (f_wr_ok && f_rd_ok);
  cov_full_then_empty:   cover ($past(full) && f_count == DEPTH - 1);
  cov_tracked_out:       cover (f_tracking && f_ahead == 0 && rd_en && f_count == DEPTH);
end
