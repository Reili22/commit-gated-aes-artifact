"""Aggregate a Vivado sweep into results/rtl/impl_<prefix>.csv.

For every results/rtl/<prefix>*/summary.csv, reports per (NT, ARCH) the median
LUT/FF/slice over the clock targets and Fmax = max over targets of
1000/(T - WNS). Throughput is 128*Fmax/gap. Default prefix: z7f_p.
"""
import csv
import glob
import os
import statistics
import sys
from collections import defaultdict

NAMES = {0: 'VAR', 1: 'DLY-WC', 2: 'CAP', 3: 'HOLD', 4: 'DLY-HOLD'}
ORDER = [0, 1, 4, 2, 3]
GAP = {0: (10, 14), 1: (14, 14), 2: (14, 14), 3: (14, 14), 4: (14, 14)}


def main(prefix='z7f_p'):
    root = os.path.join(os.path.dirname(__file__), '..', '..', 'results', 'rtl')
    rows = defaultdict(list)
    for f in sorted(glob.glob(os.path.join(root, prefix + '*', 'summary.csv'))):
        for r in csv.DictReader(open(f)):
            rows[(int(r['nt']), int(r['arch']))].append(r)
    out = []
    for nt in sorted({k[0] for k in rows}):
        for a in ORDER:
            rs = rows.get((nt, a))
            if not rs:
                continue
            med = lambda k: int(statistics.median(float(r[k]) for r in rs))
            fmax = max(float(r['fmax_mhz']) for r in rs)
            g0, g1 = GAP[a]
            tp = (128 * fmax / g0 / 1000, 128 * fmax / g1 / 1000)
            out.append(dict(nt=nt, arch=NAMES[a], lut=med('lut'), ff=med('ff'),
                            slice=med('slice'), fmax=round(fmax, 1),
                            gap=f'{g0}--{g1}' if g0 != g1 else str(g0),
                            gbps=f'{tp[1]:.2f}--{tp[0]:.2f}' if g0 != g1 else f'{tp[0]:.2f}',
                            runs=len(rs)))
    with open(os.path.join(root, f'impl_{prefix}.csv'), 'w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(out[0].keys()))
        w.writeheader()
        w.writerows(out)
    print(os.path.normpath(os.path.join(root, f'impl_{prefix}.csv')))


if __name__ == '__main__':
    main(*sys.argv[1:])
