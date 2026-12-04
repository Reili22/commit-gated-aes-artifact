#!/usr/bin/env bash
# Measures OpenTitan aes_cipher_core latency per key length (unmasked and
# masked) with Verilator in Docker. Clones the required OpenTitan sources at
# the pinned commit into OT_DIR (default C:/ext/opentitan).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OT=${OT_DIR:-/c/ext/opentitan}
COMMIT=69d82086985aee7cb338ced7a2df7dc93dd59679
if [ ! -d "$OT/.git" ]; then
  git clone -q --filter=blob:none --sparse https://github.com/lowRISC/opentitan.git "$OT"
  git -C "$OT" sparse-checkout set hw/ip/aes hw/ip/prim hw/ip/prim_generic \
    hw/ip/lc_ctrl/rtl hw/ip/edn/rtl hw/ip/entropy_src/rtl hw/ip/csrng/rtl \
    hw/ip/tlul/rtl hw/top_earlgrey/rtl
fi
git -C "$OT" checkout -q "$COMMIT"
W=${XSIM_WORK:-/c/xsimwork}/ot
mkdir -p "$W"
cp "$ROOT/sim/tb_ot_cipher.sv" "$ROOT/results/rtl/opentitan/verilator_files.f" "$W/"
for m in 0 1; do
  MSYS_NO_PATHCONV=1 docker run --rm -v "$(cygpath -w "$OT"):/ot" -v "$(cygpath -w "$W"):/w" -w /w \
    --entrypoint sh verilator/verilator:latest -c \
    "verilator --binary --timing -j 8 -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT \
     -Wno-MULTIDRIVEN -DSYNTHESIS -I/ot/hw/ip/prim/rtl --top-module tb_ot_cipher \
     -GSecMasking=$m -Mdir obj$m -f verilator_files.f > build$m.log 2>&1 && \
     ./obj$m/Vtb_ot_cipher | grep -E 'LATENCY|RESULT'"
done
