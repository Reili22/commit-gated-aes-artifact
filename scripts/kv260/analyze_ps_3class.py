"""Three-class (AES-128/192/256) evaluation of the PS-timed co-tenant attack.

Uses the same 2,400 trials as analyze_ps_noisy.py (results/kv260_ps_cotenant_raw.csv)
and the same nearest-median classifier and seeds, and adds
  * a label-permutation test of the held-out accuracy (2,000 permutations),
  * pairwise accuracies (128 vs 192, 192 vs 256),
  * a plug-in mutual-information estimate I(mode; ticks) with a
    permutation-based bias reference.
Writes results/kv260_ps_cotenant_3class.txt.
"""
import csv
import math
import random
import statistics
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
rows = [(int(r["victim_mode"]), int(r["arch"]), int(r["ps_ticks"]))
        for r in csv.DictReader((ROOT / "results" / "kv260_ps_cotenant_raw.csv").open())]


def split(data, seed):
    data = list(data)
    random.Random(seed).shuffle(data)
    cut = len(data) // 2
    return data[:cut], data[cut:]


def fit_predict(train, test, labels):
    cent = {k: statistics.median(t for m, t in train if m == k) for k in labels}
    return [min(labels, key=lambda k: abs(t - cent[k])) for _, t in test], cent


def acc_of(train, test, labels):
    pred, cent = fit_predict(train, test, labels)
    return sum(p == m for p, (m, _) in zip(pred, test)) / len(test), pred, cent


def wilson(acc, n, z=1.96):
    den = 1 + z * z / n
    mid = (acc + z * z / (2 * n)) / den
    rad = z * math.sqrt(acc * (1 - acc) / n + z * z / (4 * n * n)) / den
    return mid - rad, mid + rad


def mi(pairs):
    n = len(pairs)
    pxy, px, py = Counter(pairs), Counter(x for x, _ in pairs), Counter(y for _, y in pairs)
    return sum(c / n * math.log2(c * n / (px[x] * py[y])) for (x, y), c in pxy.items())


out = []
for arch, name in ((0, "VAR"), (1, "HOLD")):
    data = [(m, t) for m, a, t in rows if a == arch]
    labels = (0, 1, 2)
    train, test = split(data, 260 + arch)
    acc, pred, cent = acc_of(train, test, labels)
    lo, hi = wilson(acc, len(test))
    conf = [[sum(1 for p, (m, _) in zip(pred, test) if m == i and p == j) for j in labels] for i in labels]
    rng = random.Random(7)
    ge, NPERM = 0, 2000
    for _ in range(NPERM):
        lab = [m for m, _ in data]
        rng.shuffle(lab)
        perm = list(zip(lab, [t for _, t in data]))
        ptr, pte = split(perm, 260 + arch)
        if acc_of(ptr, pte, labels)[0] >= acc:
            ge += 1
    pval = (ge + 1) / (NPERM + 1)
    pair = {}
    for a, b in ((0, 1), (1, 2), (0, 2)):
        sub = [(m, t) for m, t in data if m in (a, b)]
        tr, te = split(sub, 260 + arch)
        pair[(a, b)] = acc_of(tr, te, (a, b))[0]
    mi_obs = mi(data)
    rng = random.Random(9)
    mi_null = []
    for _ in range(500):
        lab = [m for m, _ in data]
        rng.shuffle(lab)
        mi_null.append(mi(list(zip(lab, [t for _, t in data]))))
    mi_null.sort()
    line = (f"{name} three-class: train={len(train)} test={len(test)} centroids={cent} "
            f"accuracy={acc:.4f} wilson95=[{lo:.4f},{hi:.4f}] perm_p={pval:.4g} confusion={conf}\n"
            f"{name} pairwise: 128v192={pair[(0,1)]:.4f} 192v256={pair[(1,2)]:.4f} 128v256={pair[(0,2)]:.4f}\n"
            f"{name} plug-in MI={mi_obs:.4f} bit; permutation null median={mi_null[250]:.4f} "
            f"95th pct={mi_null[475]:.4f} (bias of the plug-in estimator)")
    print(line)
    out.append(line)
(ROOT / "results" / "kv260_ps_cotenant_3class.txt").write_text("\n".join(out) + "\n")
