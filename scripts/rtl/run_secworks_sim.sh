#!/usr/bin/env bash
# Usage: run_secworks_sim.sh <orig|cg>   (orig = upstream secworks/aes, cg = commit-gated patch)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
V=$1; SRC="$ROOT/third_party/secworks_aes"; [ "$V" = cg ] && SRC="$ROOT/third_party/secworks_aes_cg"
WORK=${XSIM_WORK:-/tmp/xsimwork}/secworks_$V
mkdir -p "$WORK"; cp "$SRC"/*.v "$ROOT/sim/tb_secworks.sv" "$ROOT/build/stim/secworks/vec.txt" "$WORK/"
cd "$WORK"
VIVADO_DIR=${VIVADO_DIR:?set VIVADO_DIR to the Vivado 2022.2 install directory}
W=$(cygpath -w "$VIVADO_DIR/bin")
{
  echo "@echo off"
  echo "call $W\xvlog.bat --nolog -sv aes_sbox.v aes_inv_sbox.v aes_key_mem.v aes_encipher_block.v aes_decipher_block.v aes_core.v tb_secworks.sv > xvlog.out 2>&1 || exit /b 1"
  echo "call $W\xelab.bat --nolog -debug off tb_secworks -s snap > xelab.out 2>&1 || exit /b 2"
  echo "call $W\xsim.bat snap --nolog -R > xsim.out 2>&1"
} > run.bat
cmd //c "$(cygpath -w "$WORK")\run.bat" || { grep -i error xvlog.out xelab.out | head; exit 1; }
grep -E "LATENCY|RESULT|ERROR" xsim.out | head -12
