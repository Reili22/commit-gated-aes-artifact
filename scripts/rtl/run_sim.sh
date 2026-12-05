#!/usr/bin/env bash
# Usage: [ARB=n] run_sim.sh <ARCH> <NT> <stim_dir> [extra xsim plusargs...]
# Compiles rtl/*.v + sim/tb_mt_engine.sv with Vivado 2022.2 xsim and runs it.
# xsim cannot handle spaces in paths, so everything runs in a space-free
# work directory (XSIM_WORK, default /tmp/xsimwork) and event logs are copied
# back into <stim_dir>.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ARCH=$1; NT=$2; STIM="$(cd "$3" && pwd)"; shift 3
VIVADO_DIR=${VIVADO_DIR:?set VIVADO_DIR to the Vivado 2022.2 install directory}
XBIN=$VIVADO_DIR/bin
BASE=${XSIM_WORK:-/tmp/xsimwork}
ARB=${ARB:-0}
WORK="$BASE/arch${ARCH}_nt${NT}_arb${ARB}_$(basename "$STIM")"
mkdir -p "$WORK/stim"
cp "$ROOT"/rtl/*.v "$ROOT"/sim/tb_mt_engine.sv "$WORK/"
cp "$STIM"/*.txt "$WORK/stim/"
cd "$WORK"
PLUS=""
for p in "$@"; do PLUS="$PLUS -testplusarg \"$p\""; done
W=$(cygpath -w "$XBIN")
{
  echo "@echo off"
  echo "call $W\xvlog.bat --nolog -sv aes_sbox.v aes_round.v aes_mt_engine.v tb_mt_engine.sv > xvlog.out 2>&1 || exit /b 1"
  echo "call $W\xelab.bat --nolog -debug off -generic_top \"ARCH=$ARCH\" -generic_top \"NT=$NT\" -generic_top \"ARB=$ARB\" tb_mt_engine -s snap > xelab.out 2>&1 || exit /b 2"
  echo "call $W\xsim.bat snap --nolog -R -testplusarg \"DIR=stim\" $PLUS > xsim.out 2>&1"
} > run.bat
cmd //c "$(cygpath -w "$WORK")\run.bat" || { cat xvlog.out xelab.out 2>/dev/null | grep -iE "error" | head; exit 1; }
cp stim/events_arch${ARCH}.csv "$STIM/" 2>/dev/null || true
cp xsim.out "$STIM/xsim_arch${ARCH}.out"
grep -E "RESULT|ERROR|Fatal|FATAL" xsim.out | head -20
