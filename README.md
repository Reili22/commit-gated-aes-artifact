# Commit-Gated Fixed Work for Shared AES Engines

Supplementary artifact for the letter *"Resource-Release Timing Isolation for
Shared AES Engines Using Commit-Gated Fixed Work."*

An iterative AES engine runs 10, 12, or 14 rounds and expands 44, 52, or 60
key words, so its timing reveals the key length. When tenants share the round
unit and key expander, delaying the victim's output-valid signal is not
enough, because a co-tenant observes when each resource is released. The
proposed controller (HOLD) runs a public 14-round and 60-word schedule and
gates state and round-key writes outside the selected key length.

## Contents

| Path | Contents |
|---|---|
| `rtl/aes_mt_engine.v` | Multi-tenant folded AES-128/192/256 engine. `ARCH` selects VAR (0), DLY-WC (1), CAP (2), HOLD (3), or DLY-HOLD (4). `ARB` selects round robin (0), fixed priority (1), work-conserving TDM (2), or strict TDM (3). `NT` is the tenant count. |
| `rtl/aes_round.v`, `rtl/aes_sbox.v` | Round function and generated S-box |
| `rtl/kv260_release_probe.v`, `rtl/kv260_ps_aes_axi.v` | KV260 designs: PL release-interval probe and AXI4-Lite wrapper for the processor-timed attack |
| `sim/tb_mt_engine.sv` | xsim testbench with randomized valid and ready and per-event logging |
| `scripts/rtl/aes_ref.py` | Python AES reference, self-checked against FIPS-197 and the `cryptography` package |
| `scripts/rtl/gen_stim.py` | Functional, single-tenant, and co-tenant attack stimuli |
| `scripts/rtl/analyze_attack.py` | Key-length classifier and mutual information from the attacker's own timing |
| `scripts/rtl/analyze_scale.py` | Attack across arbiters and tenant counts, with a shuffled-label null and a naive-Bayes classifier |
| `formal/ni/` | SymbiYosys 2-safety miter (`ni_miter.sv`) and the two-tenant round-robin tasks (`ni.sby`) |
| `formal/scale/` | Proofs across arbiters (`arbiters.sby`, `dlywc_arbiters.sby`), tenant counts (`tenants.sby`), and the data-isolation miter (`data_iso.sby`) |
| `scripts/rtl/vivado_rtl_impl.tcl`, `run_impl.sh`, `make_tables.py` | Out-of-context implementation sweep and its summary |
| `scripts/kv260/` | KV260 builds, board scripts, bare-metal measurement program, and analysis |
| `third_party/secworks_aes/` | Upstream secworks/aes (BSD-2-Clause), pinned commit in `UPSTREAM_COMMIT` |
| `third_party/secworks_aes_cg/`, `third_party/secworks_commit_gated.patch` | The same core with commit-gated fixed work (43 changed lines) |
| `formal/secworks/`, `sim/tb_secworks*.sv`, `scripts/rtl/analyze_shared.py` | NI miter, functional and latency test, and shared-engine attack for secworks/aes |
| `sim/tb_ot_cipher.sv`, `scripts/rtl/run_opentitan_latency.sh` | OpenTitan `aes_cipher_core` latency per key length (Verilator) |
| `results/` | Recorded outputs of every experiment in the letter |

## Requirements

- Python 3 with `cryptography`
- Vivado 2022.2 for xsim and implementation, and Vitis 2022.2 for the KV260
  software build
- Docker with the `hdlc/formal:all` image (SymbiYosys, Yices, ABC) and,
  for OpenTitan, a Verilator image
- A POSIX shell. On Windows, Git Bash works.

Set the tool locations before running the scripts:

```bash
export VIVADO_DIR=/path/to/Xilinx/Vivado/2022.2
export VITIS_DIR=/path/to/Xilinx/Vitis/2022.2      # KV260 only
```

xsim and the Xilinx compiler wrappers do not accept paths that contain
spaces, so the scripts copy sources into a work directory given by
`XSIM_WORK` and `VIVADO_WORK` (default `/tmp/xsimwork` and `/tmp/vivwork`).
Choose a space-free location if the default is not one.

## Reproduce

```bash
bash scripts/rtl/reproduce_all.sh                 # two-tenant results
bash scripts/rtl/reproduce_scale.sh               # arbiters and tenant counts
# either script accepts --skip-impl and --skip-formal
```

Individual steps:

```bash
python scripts/rtl/aes_ref.py
python scripts/rtl/gen_stim.py attack build/stim/attack
bash   scripts/rtl/run_sim.sh 3 2 build/stim/attack          # ARCH=3 (HOLD), 2 tenants
python scripts/rtl/analyze_attack.py build/stim/attack
cd formal/ni && docker run --rm -v "$PWD/../..:/work" -w /work/formal/ni hdlc/formal:all sby -f ni.sby prove_hold
```

### KV260 measurements

Release intervals measured by PL counters:

```powershell
.\scripts\kv260\run_build.ps1
.\scripts\kv260\run_on_board.ps1        # writes results/kv260_board_release.csv
```

Processor-timed attack: build the hardware with
`scripts/kv260/build_ps_aes.tcl`, the standalone platform with
`scripts/kv260/build_ps_measure.tcl`, and the DDR-linked program with
`scripts/kv260/build_ps_measure_ddr.sh`. Then run:

```bash
xsct scripts/kv260/run_ps_measure.tcl "$PWD"
python scripts/kv260/analyze_ps_noisy.py     # results/kv260_ps_cotenant_summary.txt
python scripts/kv260/analyze_ps_3class.py    # results/kv260_ps_cotenant_3class.txt
```

The program runs 2,400 shuffled trials, 400 per controller and victim mode.
Tenant 0 is the victim. Tenant 1 uses a fixed AES-256 key, queues behind the
victim, and records only its own processor-measured time. The AXI interface
exposes no PL cycle counter.

## Expected results

Two tenants, round-robin arbitration:

| Controller | Own result gap (128/192/256) | Co-tenant interval | Attack accuracy | Formal NI |
|---|---|---|---|---|
| VAR | 10/12/14 | 20/22/24 | 100% | counterexample |
| DLY-WC | 14/14/14 | 20/22/24 | 100% | counterexample |
| DLY-HOLD | 14/14/14 | 28/28/28 | chance | proved |
| CAP | 14/14/14 | 28/28/28 | chance | proved |
| HOLD | 14/14/14 | 28/28/28 | chance | proved |

KV260 processor-timed attack, held-out accuracy:

| Controller | 128 vs. 256 | Three-class |
|---|---|---|
| VAR | 98.3% | 64.3% |
| HOLD | 50.8% | 35.3% |
| Chance | 50.0% | 33.3% |

On the KV260 (XCK26) with two tenants, HOLD reaches 417.7 MHz and 3.82 Gb/s,
and VAR reaches 424.6 MHz. The throughput cost of HOLD relative to VAR is
29.7%, 15.7%, and 1.6% for AES-128, AES-192, and AES-256. At equal clock, the
cycle cost of padding 10 and 12 rounds to 14 is 28.6% and 14.3%.

Third-party engines:

| Engine | Key init (128/256) | Block (128/192/256) | Shared attack | Formal NI |
|---|---|---|---|---|
| OpenTitan `aes_cipher_core`, unmasked | - | 11/13/15 | - | - |
| OpenTitan `aes_cipher_core`, masked (DOM) | - | 55/65/71 | - | - |
| secworks/aes | 15/19 | 53/-/73 | 100% | counterexample |
| secworks/aes with commit-gated patch | 19/19 | 73/-/73 | chance | proved |

## Result files

- `results/rtl/formal_summary.txt`: all `formal/ni/ni.sby` tasks.
  `formal_regression.txt` reruns the prove tasks with the shipped miter.
- `results/rtl/formal_scale_summary.txt`: `formal/scale` proofs across
  arbiters and tenant counts. The unbounded `data_iso.sby` proofs did not
  converge within our time budget.
- `results/rtl/attack_summary.csv`, `scale_attack.csv`: co-tenant attacks.
- `results/rtl/impl_z7f_p.csv`, `impl_k26f_p.csv`, and the per-target
  `summary.csv` files: post-route implementation. `scale_z7_p6.0` and
  `scale_z7_p6.5` hold the four- and eight-tenant sweeps.
- `results/rtl/secworks/`, `results/rtl/opentitan/`: third-party engines.
- `results/kv260_*`: KV260 board measurements and raw trials.

## Scope

The guarantee covers the tenant-visible handshakes `kl_ready`, `key_ready`,
`rq_ready`, and `rs_valid`. It does not cover power, electromagnetic, or
fault leakage.

## License

MIT for our code (see `LICENSE`). The secworks/aes sources keep their
BSD-2-Clause license.
