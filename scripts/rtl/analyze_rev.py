"""Revision analysis of the co-tenant attack across tenant counts and arbiters.

For each stimulus directory (build/stim/atk_*), and each controller, reports
  * MI     : plug-in mutual information between the victim's secret mode and
             each attacker result interval (bits), as in analyze_attack.py,
  * MI95   : 95th percentile of the same estimator after shuffling the victim
             modes across epochs (200 permutations); MI <= MI95 means no
             detectable dependence,
  * accNB  : held-out accuracy of a per-epoch naive-Bayes classifier that uses
             ALL attacker intervals of an epoch (trained on the first half of
             the epochs, tested on the second half),
  * base   : majority-class share of the test half (chance baseline).
Usage: python analyze_rev.py <stim_dir> [<stim_dir> ...]
"""
import math
import os
import random
import sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(__file__))
from analyze_attack import NAMES, epochs, mutual_info  # noqa: E402


def nb_accuracy(eps, modes):
    n = min(len(eps), len(modes))
    half = n // 2
    cnt = defaultdict(Counter)
    for i in range(half):
        cnt[modes[i]].update(eps[i])
    support = set(g for c in cnt.values() for g in c)
    for i in range(half, n):
        support.update(eps[i])
    prior = Counter(modes[:half])

    def score(m, gaps):
        tot = sum(cnt[m].values()) + len(support)
        return math.log(prior[m] + 1) + sum(math.log((cnt[m][g] + 1) / tot) for g in gaps)

    ok = 0
    for i in range(half, n):
        pred = max((0, 1, 2), key=lambda m: (score(m, eps[i]), -m))
        ok += pred == modes[i]
    test = modes[half:n]
    return ok / (n - half), max(Counter(test).values()) / len(test)


def analyze(d):
    modes = [int(x) for x in open(os.path.join(d, 'victim_modes.txt')).read().split()]
    rp = os.path.join(d, 'roles.txt')
    att, vic = map(int, open(rp).read().split()) if os.path.exists(rp) else (0, 1)
    rows = []
    for arch, name in NAMES.items():
        p = os.path.join(d, f'events_arch{arch}.csv')
        if not os.path.exists(p):
            continue
        eps = epochs(p, att, vic, full=os.path.basename(d.rstrip('/')).endswith('L'))
        n = min(len(eps), len(modes))
        eps, md = eps[:n], modes[:n]
        mi = mutual_info([(md[i], g) for i in range(n) for g in eps[i]])
        rng = random.Random(1)
        null = []
        for _ in range(200):
            pm = md[:]
            rng.shuffle(pm)
            null.append(mutual_info([(pm[i], g) for i in range(n) for g in eps[i]]))
        null.sort()
        acc, base = nb_accuracy(eps, md)
        nint = sum(len(e) for e in eps)
        rows.append((name, n, nint, mi, null[189], acc, base))
    return rows


def main():
    print('dir,arch,epochs,intervals,mi_bits,mi_null95,acc_nb,baseline')
    for d in sys.argv[1:]:
        for name, n, nint, mi, m95, acc, base in analyze(d):
            print(f'{os.path.basename(d)},{name},{n},{nint},{mi:.4f},{m95:.4f},{acc:.3f},{base:.3f}')


if __name__ == '__main__':
    main()
