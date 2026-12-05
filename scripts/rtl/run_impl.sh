#!/usr/bin/env bash
# Usage: run_impl.sh <out_subdir> <part> <period_ns> "<arch list>" "<nt list>" [jobs]
# Runs vivado_rtl_impl.tcl for every (ARCH, NT) pair, `jobs` at a time.
# Vivado runs in a space-free work directory (VIVADO_WORK, default /tmp/vivwork).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SUB=$1; PART=$2; PER=$3; ARCHS=$4; NTS=$5; JOBS=${6:-5}
BASE=${VIVADO_WORK:-/tmp/vivwork}
mkdir -p "$BASE/rtl" "$BASE/$SUB"
cp "$ROOT"/rtl/*.v "$BASE/rtl/"
cp "$ROOT/scripts/rtl/vivado_rtl_impl.tcl" "$BASE/"
VIVADO_DIR=${VIVADO_DIR:?set VIVADO_DIR to the Vivado 2022.2 install directory}
VIV=$(cygpath -w "$VIVADO_DIR/bin/vivado.bat")
BW=$(cygpath -w "$BASE")
for nt in $NTS; do for a in $ARCHS; do
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 5; done
  (
    L="$BASE/$SUB/log_a${a}_n${nt}_p${PER}"
    mkdir -p "$L"
    cd "$L"
    cmd //c "$VIV -mode batch -nojournal -log vivado.log -source $BW\\vivado_rtl_impl.tcl -tclargs $BW\\rtl $BW\\$SUB $a $nt $PART $PER" > stdout.txt 2>&1
    echo "done arch=$a nt=$nt period=$PER"
  ) &
done; done
wait
mkdir -p "$ROOT/results/rtl/$SUB"
cp "$BASE/$SUB/summary.csv" "$ROOT/results/rtl/$SUB/" 2>/dev/null
cat "$BASE/$SUB/summary.csv"
