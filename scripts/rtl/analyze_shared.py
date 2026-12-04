"""Key-length inference against a time-shared third-party AES core.

Reads shared_events.csv from sim/tb_secworks_shared.sv: EPOCH rows carry the
victim's secret key length, ATT rows are the attacker's own completion
cycles. Feature: interval between consecutive attacker completions within an
epoch. Nearest-centroid classifier trained on the first half of the epochs.
"""
import csv
import math
import statistics
import sys
from collections import Counter, defaultdict


def main(path):
    epochs, cur = [], None
    for r in csv.DictReader(open(path)):
        c = int(r['cycle'])
        if r['event'] == 'EPOCH':
            cur = [int(r['arg']), []]
            epochs.append(cur)
        elif r['event'] == 'ATT' and cur is not None:
            cur[1].append(c)
    obs = []
    for kl, att in epochs:
        obs += [(kl, b - a) for a, b in zip(att, att[1:])]
    half = len(obs) // 2
    tr = defaultdict(list)
    for kl, g in obs[:half]:
        tr[kl].append(g)
    cent = {k: statistics.mean(v) for k, v in tr.items()}
    test = obs[half:]
    acc = sum(min(cent, key=lambda k: (abs(cent[k] - g), k)) == kl for kl, g in test) / len(test)
    n = len(obs)
    pxy, px, py = Counter(obs), Counter(k for k, _ in obs), Counter(g for _, g in obs)
    mi = sum(c / n * math.log2(c * n / (px[x] * py[y])) for (x, y), c in pxy.items())
    hist = {('AES-128', 'AES-256')[k]: sorted(Counter(g for kk, g in obs if kk == k).items())
            for k in (0, 1)}
    print(f'observations={n} acc={acc:.3f} MI={mi:.3f} bits (max 1)  intervals={hist}')


if __name__ == '__main__':
    main(sys.argv[1])
