#!/usr/bin/env bash
# Link ps_measure.c into DDR (ps_measure.ld) against the standalone BSP that
# build_ps_measure.tcl generated. The Vitis default script places the program
# in OCM, which is too small for the 2,400-trial table. The Xilinx gcc wrapper
# splits paths at spaces, so the build runs in a space-free staging directory.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VITIS_DIR=${VITIS_DIR:?set VITIS_DIR to the Vitis 2022.2 install directory}
GNU=${GNU:-$VITIS_DIR/gnu/aarch64/nt/aarch64-none/bin}
STAGE=${STAGE:-/tmp/vivwork/ps_sw}
BSP="$ROOT/build/kv260_ps_sw/kv260_ps_platform/export/kv260_ps_platform/sw/kv260_ps_platform/standalone_domain"
mkdir -p "$STAGE/inc" "$STAGE/lib"
cp -r "$BSP/bspinclude/include/." "$STAGE/inc/"
cp "$BSP/bsplib/lib/"* "$STAGE/lib/"
cp "$ROOT/scripts/kv260/ps_measure.c" "$ROOT/scripts/kv260/ps_measure.ld" "$STAGE/"
cd "$STAGE"
"$GNU/aarch64-none-elf-gcc" -O2 -Iinc -c ps_measure.c -o ps_measure.o
"$GNU/aarch64-none-elf-gcc" -Wl,-T,ps_measure.ld -Llib -o ps_measure_ddr.elf \
  ps_measure.o -Wl,--start-group,-lxil,-lgcc,-lc,--end-group
cp ps_measure_ddr.elf "$ROOT/build/kv260_ps_sw/ps_measure_ddr.elf"
echo "$ROOT/build/kv260_ps_sw/ps_measure_ddr.elf"
