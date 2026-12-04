#!/usr/bin/env bash
# One-command reproduction of the RTL, attack, formal, and implementation
# results. Requirements: Python 3 with `cryptography`; Vivado 2022.2 at
# D:/Xilinx/Vivado/2022.2 (for xsim and implementation); Docker with the
# hdlc/formal:all image (for SymbiYosys).
#
#   bash scripts/rtl/reproduce_all.sh [--skip-impl] [--skip-formal]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
SKIP_IMPL=0; SKIP_FORMAL=0
for a in "$@"; do
  case $a in --skip-impl) SKIP_IMPL=1;; --skip-formal) SKIP_FORMAL=1;; esac
done

echo "[1/5] reference model self-test"
python scripts/rtl/aes_ref.py
python scripts/rtl/gen_sbox.py

echo "[2/5] functional regression (4 seeds x 5 controllers, random backpressure)"
python scripts/rtl/gen_stim.py func build/stim/func
for s in 1 2 3; do python scripts/rtl/gen_stim.py func build/stim/func_s$s --seed $s; done
for a in 0 1 2 3 4; do
  bash scripts/rtl/run_sim.sh $a 2 build/stim/func PREQ0=70 PREQ1=60 PRDY0=60 PRDY1=80
  for s in 1 2 3; do
    bash scripts/rtl/run_sim.sh $a 2 build/stim/func_s$s PREQ0=50 PREQ1=75 PRDY0=40 PRDY1=90
  done
done

echo "[3/5] single-tenant service timing and co-tenant attack"
python scripts/rtl/gen_stim.py single build/stim/single
python scripts/rtl/gen_stim.py attack build/stim/attack --epochs 300 --blocks 8
for a in 0 1 2 3 4; do
  bash scripts/rtl/run_sim.sh $a 2 build/stim/single
  bash scripts/rtl/run_sim.sh $a 2 build/stim/attack MAXCYC=5000000
done
python scripts/rtl/analyze_attack.py build/stim/attack
mkdir -p results/rtl && cp build/stim/attack/attack_summary.csv results/rtl/

if [ $SKIP_FORMAL -eq 0 ]; then
  echo "[4/5] formal noninterference (SymbiYosys self-composition)"
  (cd formal/ni && MSYS_NO_PATHCONV=1 docker run --rm \
     -v "$(cygpath -w "$ROOT" 2>/dev/null || echo "$ROOT"):/work" -w /work/formal/ni \
     hdlc/formal:all sby -f -j 6 ni.sby | grep -E "DONE|summary: +failed|summary: +reached" \
     | tee "$ROOT/results/rtl/formal_summary.txt")
fi

echo "[extra] third-party IP: secworks/aes original vs commit-gated, OpenTitan latency"
bash scripts/rtl/run_secworks_sim.sh orig
bash scripts/rtl/run_secworks_sim.sh cg
if [ $SKIP_FORMAL -eq 0 ]; then
  for t in orig cg; do
    (cd formal/secworks && MSYS_NO_PATHCONV=1 docker run --rm        -v "$(cygpath -w "$ROOT" 2>/dev/null || echo "$ROOT"):/work" -w /work/formal/secworks        hdlc/formal:all sby -f sw_$t.sby prove cover | grep -E "DONE|summary: +failed|summary: +reached")
  done
fi
bash scripts/rtl/run_opentitan_latency.sh

if [ $SKIP_IMPL -eq 0 ]; then
  echo "[5/5] Vivado out-of-context implementation sweep"
  for p in 4.5 5.0 5.5 6.0 6.5; do
    bash scripts/rtl/run_impl.sh z7f_p$p xc7z020clg484-1 $p "0 1 2 3 4" "1 2" 5
  done
  bash scripts/rtl/run_impl.sh k26f_p2.5 xck26-sfvc784-2LV-c 2.5 "0 1 2 3 4" "2" 5
  python scripts/rtl/make_tables.py z7f_p
  python scripts/rtl/make_tables.py k26f_p
fi
