# fifo-arbiter-formal

A synchronous FIFO and a round-robin arbiter in SystemVerilog, each proven
unbounded with SVA and [SymbiYosys](https://github.com/YosysHQ/sby) using
k-induction. Each design also carries a planted bug, with the
counterexample the tool finds for it.

![formal](https://github.com/realquilly/fifo-arbiter-formal/actions/workflows/formal.yml/badge.svg)

## Results

```
$ scripts/run_proofs.sh
DESIGN       TASK   RESULT  EXPECTED  TIME
------       ----   ------  --------  ----
fifo         prove  PASS    yes       3s
fifo         cover  PASS    yes       1s
fifo         bug    FAIL    yes       2s
rr_arbiter   prove  PASS    yes       2s
rr_arbiter   cover  PASS    yes       2s
rr_arbiter   bug    FAIL    yes       3s
```

Every design has three tasks:

| Task    | What it shows |
|---------|---------------|
| `prove` | All assertions hold in every reachable state, unbounded (k-induction). |
| `cover` | Every cover point is reachable, so the proof is not passing vacuously. |
| `bug`   | The same proof with a planted bug fails, so the properties actually catch it. |

## Designs and properties

### FIFO ([rtl/fifo.sv](rtl/fifo.sv), [formal/fifo_props.svh](formal/fifo_props.svh))

Parameterised width and depth, first-word fall-through output. Writes while
full and reads while empty are ignored. The only assumption is that the
design starts in reset, so every input sequence is checked.

| Property | Checks |
|----------|--------|
| `ast_count_bound` | Occupancy never exceeds `DEPTH`. |
| `ast_empty_flag`, `ast_full_flag` | `empty`/`full` match the occupancy exactly. |
| `ast_count_next` | Occupancy changes by exactly the accepted writes minus accepted reads. |
| `ast_reset_empty` | Reset leaves the FIFO empty. |
| `ast_dout_matches` | **Data integrity:** a written value comes out unchanged and in order. |

Data integrity uses a tracked entry: the solver picks any one write
(`f_pick` is unconstrained), and the properties follow it to the head of the
queue. Because the pick is arbitrary, the proof covers every write. Two
helper invariants (`ast_tracked_in_fifo`, `ast_tracked_in_mem`) tie the
tracker to the pointers and memory so that induction closes.

### Round-robin arbiter ([rtl/rr_arbiter.sv](rtl/rr_arbiter.sv), [formal/rr_arbiter_props.svh](formal/rr_arbiter_props.svh))

`N` requesters, one-hot rotating priority, grant computed with the
double-width `x & ~(x - prio)` trick.

| Property | Checks |
|----------|--------|
| `ast_gnt_onehot0` | At most one grant per cycle. |
| `ast_gnt_needs_req` | Only requesters that are asking get granted. |
| `ast_work_conserving` | If anyone requests, someone is granted. |
| `ast_bounded_wait` | **Fairness:** a held request waits at most `N-1` cycles. |

Fairness assumes a requester keeps asking until it is granted
(`asm_req_held`). The bound needs a strengthening invariant to prove by
induction: each cycle a requester waits, priority moves at least one step
closer to it, so `wait + distance(prio, i) <= N-1` (`ast_wait_vs_prio`).

## Planted bugs and their counterexamples

Each design has a bug behind a define (`FIFO_BUG`, `ARB_BUG`), enabled only
by the `bug` task. Tables below are from
[scripts/cex_table.py](scripts/cex_table.py), which prints a trace as a
text waveform.

### FIFO: missing full check

`do_wr = wr_en` instead of `wr_en && !full`.

```
$ scripts/cex_table.py build/fifo_bug/engine_0/trace.vcd -s rst wr_en full din 'mem<0>' wr_ptr rd_ptr f_count
step      0   1   2   3   4   5   6   7
rst       1   0   0   0   0   0   0   0
wr_en     0   1   1   1   1   1   0   0
full      0   0   0   0   0   1   0   0
din       0 117 117 125 117 140   0   0
mem<0>  117 117 117 117 117 117 140 140
wr_ptr    2   0   1   2   3   4   5   5
rd_ptr    3   0   0   0   0   0   0   0
f_count   7   0   1   2   3   4   5   5
```

Four writes fill the FIFO (`full` at step 5). The fifth write is accepted
anyway, overwrites the oldest entry (`mem<0>` 117 → 140) and pushes the
occupancy to 5: `ast_count_bound` fails at step 6. Step 0 values are
arbitrary because the design is in reset (wr_ptr − rd_ptr reads as 7
there, but no assertion is checked before reset completes).

### Arbiter: no wrap-around in the priority search

The grant ignores the upper half of the doubled request vector, so a
requester below the current priority is skipped until priority wraps back
round to it, even when nobody else is asking.

```
$ scripts/cex_table.py build/rr_arbiter_bug/engine_0/trace.vcd -s rst req gnt prio -b req gnt prio
step    0    1    2    3
rst     1    0    0    0
req  0000 0001 0001 0001
gnt  0000 0001 0000 0000
prio 0000 0001 0010 0010
```

Requester 0 is granted at step 1, so priority moves to requester 1. At step
2 requester 0 is the only one asking, but it sits below the priority
pointer and the search no longer wraps: no grant, and
`ast_work_conserving` fails.

## Running it

Needs [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) on
`PATH` (Linux or WSL).

```sh
scripts/run_proofs.sh          # every task, summary table, non-zero exit on surprise
scripts/run_proofs.sh fifo     # one design
scripts/cex_table.py build/<design>_bug/engine_0/trace.vcd
```

Logs, traces and work directories go to `build/`. CI runs the same script on
every push and keeps `build/` as an artifact.

## Layout

```
rtl/        designs
formal/     properties (.svh) and SymbiYosys configs (.sby)
scripts/    proof runner and counterexample viewer
```

## Notes

- **Why `` `include `` and not `bind`:** open-source Yosys does not support
  `bind` (that needs the commercial Verific front end). The property files
  are kept separate and included under `` `ifdef FORMAL ``, so they sit in
  the module scope and can see internal state directly.
- **Mutation checks:** beyond the planted bugs, the properties were checked
  against a FIFO that reads the wrong slot (caught by `ast_dout_matches`) and
  an arbiter whose priority never rotates (caught by `ast_wait_vs_prio`).

## AI use

Developed with the help of [Claude Code](https://claude.com/claude-code).

## Licence

MIT
