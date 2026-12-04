# Commit-gated AES revision artifact

Source code and selected raw results for *Resource-Release Timing Isolation for Shared AES Engines Using Commit-Gated Fixed Work*.

## Contents

- `rtl/`, `sim/`: AES engine, KV260 designs, and testbenches.
- `formal/`: noninterference and revision SymbiYosys tasks.
- `scripts/`: reference model, stimulus, analysis, and build scripts.
- `third_party/`: secworks/aes sources, license, and patch.
- `results/`: selected raw board trials and reported summaries.

## Reproduce

Requires Python 3 with `cryptography`, Vivado 2022.2, Docker with `hdlc/formal:all`, and a POSIX shell. The board experiment also requires an AMD KV260. Tool paths in the scripts can be adjusted for the local installation.

```sh
python scripts/rtl/aes_ref.py
python scripts/kv260/analyze_ps_3class.py
bash scripts/rtl/reproduce_all.sh
bash scripts/rtl/reproduce_revision.sh
```

The `.sby` files in `formal/rev/` run from that directory. The recorded summaries include intermediate failed runs as provenance; use the final task outcomes when comparing with the paper.

`SHA256SUMS.txt` records the checksums of every other file.
