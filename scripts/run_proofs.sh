#!/usr/bin/env bash
# Run every SymbiYosys task in formal/ and print a summary table.
#
# A task "meets expectation" when it passes, or, for the planted-bug tasks
# (marked `expect fail` in their .sby), when it fails. Exits non-zero if any
# task does not meet expectation, so it can gate CI.
#
# Usage: scripts/run_proofs.sh            # all tasks
#        scripts/run_proofs.sh fifo       # only formal/fifo.sby
set -uo pipefail

cd "$(dirname "$0")/.."

if ! command -v sby >/dev/null; then
  echo "error: sby not on PATH (install OSS CAD Suite and add its bin/ to PATH)" >&2
  exit 2
fi

out=build
mkdir -p "$out"

filter=${1:-}
unmet=0
cexes=()

printf '%-12s %-6s %-7s %-9s %s\n' DESIGN TASK RESULT EXPECTED TIME
printf '%-12s %-6s %-7s %-9s %s\n' ------ ---- ------ -------- ----

for sby_file in formal/*.sby; do
  name=$(basename "$sby_file" .sby)
  [[ -n $filter && $name != "$filter" ]] && continue

  for task in $(sby --dumptasks "$sby_file"); do
    dir="$out/${name}_${task}"
    log="$out/${name}_${task}.log"
    start=$SECONDS

    # sby resolves [files] paths against the current directory, so run it
    # from formal/. The work dir is relative because sby does not quote
    # paths internally and breaks if the checkout path contains a space.
    if (cd formal && sby -f -d "../$dir" "$name.sby" "$task") >"$log" 2>&1; then
      met=yes
    else
      met=NO
      unmet=$((unmet + 1))
    fi

    result=$(cut -d' ' -f1 "$dir/status" 2>/dev/null || echo ERROR)
    printf '%-12s %-6s %-7s %-9s %ss\n' "$name" "$task" "$result" "$met" "$((SECONDS - start))"

    # Record where each failing proof broke and which trace shows it.
    if [[ $result == FAIL ]]; then
      what=$(grep -m1 -o 'failed assertion .* step [0-9]*' "$log" || true)
      cexes+=("$name/$task: ${what:-see $log}")
      cexes+=("    trace: $dir/engine_0/trace.vcd")
    fi
  done
done

if ((${#cexes[@]})); then
  echo
  echo "Counterexamples:"
  printf '  %s\n' "${cexes[@]}"
fi

echo
if ((unmet)); then
  echo "$unmet task(s) did not meet expectation. Logs are in $out/."
  exit 1
fi
echo "All tasks met expectation."
