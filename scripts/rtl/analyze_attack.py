"""Co-tenant key-length inference from the attacker's own service timing.

Reads build/stim/attack/events_arch<N>.csv and victim_modes.txt. For each
victim epoch (victim key_ready .. victim's next key load), the attacker's
feature is the multiset of its own response-to-response intervals, i.e. what
it can time on its own interface. A nearest-centroid classifier on the
median interval is trained on the first half of the epochs and tested on the
second half; a single-observation classifier uses one interval only.
Chance level is 1/3 (uniform secret mode).
"""
import csv
import math
import os
import statistics
import sys
from collections import Counter, defaultdict

NAMES = {0: 'VAR', 1: 'DLY-WC', 2: 'CAP', 3: 'HOLD', 4: 'DLY-HOLD'}
MODE = {0: 'AES-128', 1: 'AES-192', 2: 'AES-256'}


def epochs(path, att=0, vic=1, full=False):
    ev = defaultdict(list)
    with open(path) as f:
        for r in csv.DictReader(f):
            ev[(int(r['tenant']), r['event'])].append(int(r['cycle']))
    kl, kr = ev[(vic, 'KL')], ev[(vic, 'KR')]
    vrs = ev[(vic, 'RS')]
    ars = ev[(att, 'RS')]
    out = []
    # full=True: window from the victim's key load (not key_ready) to its next
    # key load, so that intervals spanning the victim's whole epoch (e.g.
    # starvation under fixed priority) are included.
    for i, start in enumerate(kl if full else kr):
        end = kl[i + 1] if i + 1 < len(kl) else (vrs[-1] if vrs else start)
        a = [c for c in ars if start <= c <= end]
        if full:
            # Include the attacker's first result after the victim's next key
            # load: it closes the interval that spans the victim's blocks.
            nxt = [c for c in ars if c > end]
            a += nxt[:1]
        out.append([b - x for x, b in zip(a, a[1:])])
    return out


def mutual_info(pairs):
    n = len(pairs)
    pxy = Counter(pairs)
    px = Counter(x for x, _ in pairs)
    py = Counter(y for _, y in pairs)
    return sum(c / n * math.log2(c * n / (px[x] * py[y])) for (x, y), c in pxy.items())


def classify(train, test):
    cent = {m: statistics.mean(v) for m, v in train.items() if v}
    ok = sum(1 for m, x in test if min(cent, key=lambda k: (abs(cent[k] - x), k)) == m)
    return ok / len(test) if test else float('nan')


def main(d):
    modes = [int(x) for x in open(os.path.join(d, 'victim_modes.txt')).read().split()]
    rows = []
    for arch, name in NAMES.items():
        p = os.path.join(d, f'events_arch{arch}.csv')
        if not os.path.exists(p):
            continue
        rp = os.path.join(d, 'roles.txt')
        att, vic = map(int, open(rp).read().split()) if os.path.exists(rp) else (0, 1)
        eps = epochs(p, att, vic)
        n = min(len(eps), len(modes))
        half = n // 2
        feats = [(modes[i], statistics.median(eps[i])) for i in range(n) if eps[i]]
        tr = defaultdict(list)
        for m, x in feats[:half]:
            tr[m].append(x)
        acc_epoch = classify(tr, feats[half:])
        singles = [(modes[i], g) for i in range(n) for g in eps[i]]
        h2 = len(singles) // 2
        tr1 = defaultdict(list)
        for m, g in singles[:h2]:
            tr1[m].append(g)
        acc_single = classify(tr1, singles[h2:])
        mi = mutual_info(singles)
        gaps = {MODE[m]: sorted(Counter(g for mm, g in singles if mm == m).items())
                for m in range(3)}
        rows.append((name, n, acc_single, acc_epoch, mi, gaps))
    print(f"{'arch':9s} epochs  acc(1 obs)  acc(epoch)  MI(bits)  attacker-interval histogram per victim mode")
    for name, n, a1, ae, mi, gaps in rows:
        g = '; '.join(f"{k}: " + ','.join(f"{v}x{c}" for v, c in h[:4]) for k, h in gaps.items())
        print(f"{name:9s} {n:6d}  {a1:10.3f}  {ae:10.3f}  {mi:8.3f}  {g}")
    with open(os.path.join(d, 'attack_summary.csv'), 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['arch', 'epochs', 'acc_single', 'acc_epoch', 'mi_bits'])
        for name, n, a1, ae, mi, _ in rows:
            w.writerow([name, n, f'{a1:.4f}', f'{ae:.4f}', f'{mi:.4f}'])


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'build/stim/attack')
