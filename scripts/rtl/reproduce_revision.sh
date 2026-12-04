#!/usr/bin/env bash
# Reproduces the experiments added in the ESL revision (IEEE-ESL-Sep-26-0818):
#   1. functional regression, 5 controllers x 4 arbiters x {2,4} tenants
#   2. co-tenant attack across tenant counts and arbiters (Table III MI)
#   3. formal NI across tenant counts/arbiters and data isolation
#   4. Vivado scalability sweep (N_T = 4, 8)
#   5. three-class analysis of the KV260 processor-timed attack (Table V)
# Requirements as in reproduce_all.sh (Python 3, Vivado 2022.2, Docker with
# hdlc/formal:all).  Usage: bash scripts/rtl/reproduce_revision.sh [--skip-impl] [--skip-formal]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
SKIP_IMPL=0; SKIP_FORMAL=0
for a in "$@"; do
  case $a in --skip-impl) SKIP_IMPL=1;; --skip-formal) SKIP_FORMAL=1;; esac
done

echo "[1/5] functional regression across arbiters and tenant counts"
python scripts/rtl/gen_stim.py func build/stim/func2r --nt 2 --seed 11 >/dev/null
python scripts/rtl/gen_stim.py func build/stim/func4 --nt 4 >/dev/null
for arb in 0 1 2 3; do for a in 0 1 2 3 4; do
  ARB=$arb bash scripts/rtl/run_sim.sh $a 2 build/stim/func2r PREQ0=70 PREQ1=60 PRDY0=60 PRDY1=80 MAXCYC=2000000
  ARB=$arb bash scripts/rtl/run_sim.sh $a 4 build/stim/func4 PREQ0=70 PREQ1=60 PREQ2=50 PREQ3=80 \
    PRDY0=60 PRDY1=80 PRDY2=40 PRDY3=90 MAXCYC=2000000
done; done

echo "[2/5] co-tenant attack across arbiters and tenant counts"
DIRS=""
for nt in 2 4; do for arb in 0 2 3; do
  D=build/stim/atk_nt${nt}_arb${arb}
  python scripts/rtl/gen_stim.py attack $D --nt $nt --epochs 300 --blocks 8 >/dev/null
  for a in 0 1 2 3 4; do ARB=$arb bash scripts/rtl/run_sim.sh $a $nt $D MAXCYC=40000000; done
  DIRS="$DIRS $D"
done; done
# Fixed priority: the attacker is the lowest-priority (highest-index) tenant.
D=build/stim/atk_nt2_arb1L
python scripts/rtl/gen_stim.py attack $D --nt 2 --epochs 300 --blocks 8 --attacker-last >/dev/null
for a in 0 1 2 3 4; do ARB=1 bash scripts/rtl/run_sim.sh $a 2 $D MAXCYC=40000000; done
python scripts/rtl/analyze_rev.py build/stim/atk_nt2_arb0 $D build/stim/atk_nt2_arb2 build/stim/atk_nt2_arb3 \
  build/stim/atk_nt4_arb0 build/stim/atk_nt4_arb2 build/stim/atk_nt4_arb3 | tee results/rtl/rev_attack_scaling.csv

if [ $SKIP_FORMAL -eq 0 ]; then
  echo "[3/5] formal NI: arbiters, tenant counts, data isolation"
  W="$(cygpath -w "$ROOT" 2>/dev/null || echo "$ROOT")"
  for f in rev.sby rev2.sby rev3.sby; do
    (cd formal/rev && MSYS_NO_PATHCONV=1 docker run --rm -v "$W:/work" -w /work/formal/rev \
       hdlc/formal:all sby -f -j 6 $f | grep -E "DONE|failed assertion")
  done | tee results/rtl/rev_formal_summary.txt
fi

if [ $SKIP_IMPL -eq 0 ]; then
  echo "[4/5] Vivado scalability sweep"
  bash scripts/rtl/run_impl.sh rev_z7_p6.0 xc7z020clg484-1 6.0 "0 1 2 3 4" "4 8" 5
  bash scripts/rtl/run_impl.sh rev_z7_p6.5 xc7z020clg484-1 6.5 "0 1 2 3 4" "4 8" 5
fi

echo "[5/5] KV260 three-class analysis"
python scripts/kv260/analyze_ps_3class.py
