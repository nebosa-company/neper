#!/bin/bash
# Instruction budget of the `e.data.tableview` sort at 150,000 rows (G002), counted with
# cachegrind (deterministic; wall time on this host is not). Run inside WSL/Linux:
#   scripts/cg-tableview.sh build/cg/tableviewcg
# where the executable is the data_tableviewcg fixture built with --release for x64 linux.
# Sort cost = instructions of the full run minus the run that stops after loading.
# Budget: three sorts (one 32-bit key, one 64-bit key, a dictionary + integer pair); measured 408M at D7935, 577M before keys were rebased on their minimum.
set -eu
exe=${1:?usage: cg-tableview.sh <data_tableviewcg executable>}
budget=${BUDGET:-450000000}
count() { valgrind --tool=cachegrind --cache-sim=no --cachegrind-out-file=/dev/null "$@" 2>&1 | sed -n 's/.*I *refs: *\([0-9,]*\).*/\1/p' | tr -d ,; }
full=$(count "$exe")
load=$(count "$exe" load)
sorts=$((full - load))
printf 'load %s, with sorts %s, sorts %s (budget %s)\n' "$load" "$full" "$sorts" "$budget"
[ "$sorts" -le "$budget" ] || { echo "OVER BUDGET" >&2; exit 1; }
