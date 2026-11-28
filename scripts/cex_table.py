#!/usr/bin/env python3
"""Print a SymbiYosys counterexample trace (VCD) as a step-by-step table.

Each column is one solver step (one clock cycle) and each row is a signal,
like a text waveform. Multi-bit values are printed in decimal unless listed
with --binary (handy for one-hot vectors such as request/grant).

Usage:
    scripts/cex_table.py build/fifo_bug/engine_0/trace.vcd
    scripts/cex_table.py TRACE.vcd -s rst wr_en rd_en full wr_ptr rd_ptr f_count
    scripts/cex_table.py TRACE.vcd -s rst req gnt prio -b req gnt prio
"""

import argparse
import sys

# Signals the tool adds itself, hidden unless asked for by name.
HIDDEN_SUFFIXES = ("_EN",)
HIDDEN_NAMES = {"clk", "f_past_valid"}


def parse_vcd(path):
    """Return (signal names in file order, {name: width}, per-step {name: value})."""
    names = {}       # VCD id -> signal name, top-level module scope only
    widths = {}      # signal name -> bit width
    order = []
    step_id = None   # id of the smt_step counter
    depth = 0

    with open(path) as f:
        lines = iter(f.read().splitlines())

    for line in lines:
        tok = line.split()
        if not tok:
            continue
        if tok[0] == "$scope":
            depth += 1
        elif tok[0] == "$upscope":
            depth -= 1
        elif tok[0] == "$var":
            _, _, width, ident, name = tok[:5]
            if name == "smt_step":
                step_id = ident
            elif depth == 1:
                names[ident] = name
                widths[name] = int(width)
                order.append(name)
        elif tok[0] == "$enddefinitions":
            break

    if step_id is None:
        sys.exit(f"{path}: no smt_step counter, is this a SymbiYosys trace?")

    state = {}
    steps = []
    step_started = False

    def close_block():
        if step_started:
            steps.append(dict(state))

    for line in lines:
        if not line:
            continue
        if line[0] == "#":
            close_block()
            step_started = False
            continue
        if line[0] in "bB":
            value, ident = line[1:].split()
        elif line[0] in "01xXzZ":
            value, ident = line[0], line[1:]
        else:
            continue  # events, $dumpvars and the like
        if ident == step_id:
            step_started = True
        elif ident in names:
            state[names[ident]] = value
    close_block()

    return order, widths, steps


def fmt(bits, width, binary):
    if bits is None:
        return ""
    if binary:
        # VCD drops leading zeros; restore them so vectors line up.
        return bits.rjust(width, bits[0] if bits[0] in "xXzZ" else "0")
    if any(c in "xXzZ" for c in bits):
        return "x"
    return str(int(bits, 2))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("vcd")
    ap.add_argument("-s", "--signals", nargs="+", help="signals to show, in order")
    ap.add_argument("-b", "--binary", nargs="+", default=[], help="signals to show in binary")
    args = ap.parse_args()

    order, widths, steps = parse_vcd(args.vcd)

    missing = [s for s in (args.signals or []) + args.binary if s not in widths]
    if missing:
        sys.exit(f"unknown signal(s): {', '.join(missing)}\navailable: {', '.join(order)}")

    if args.signals:
        shown = args.signals
    else:
        shown = [n for n in order
                 if n not in HIDDEN_NAMES and not n.endswith(HIDDEN_SUFFIXES)]

    label_w = max(len("step"), *(len(n) for n in shown))
    cols = [[fmt(s.get(n), widths[n], n in args.binary) for s in steps] for n in shown]
    col_w = max([len(str(len(steps) - 1))] + [len(v) for c in cols for v in c])

    print("step".ljust(label_w), *(str(i).rjust(col_w) for i in range(len(steps))))
    for name, vals in zip(shown, cols):
        print(name.ljust(label_w), *(v.rjust(col_w) for v in vals))


if __name__ == "__main__":
    main()
