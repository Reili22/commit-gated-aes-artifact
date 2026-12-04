"""Print the first steps of a SymbiYosys miter counterexample.

Usage: python cex_diff.py <trace.vcd> [signal-substring ...]
Shows, per clock step, the public inputs and the observation outputs of both
copies (top-level miter signals) and marks the first divergence.
"""
import sys
from collections import defaultdict

path = sys.argv[1]
want = sys.argv[2:] or ['rst', 'kl_valid', 'rq_valid', 'rs_ready', 'mode_a', 'mode_b',
                        'klr_a', 'klr_b', 'kr_a', 'kr_b', 'rqr_a', 'rqr_b', 'rsv_a', 'rsv_b']
ids, scope, vals, t = {}, [], defaultdict(dict), 0
for line in open(path):
    w = line.split()
    if not w:
        continue
    if w[0] == '$scope':
        scope.append(w[2])
    elif w[0] == '$upscope':
        scope.pop()
    elif w[0] == '$var' and len(scope) == 1:
        ids.setdefault(w[3], w[4])
    elif w[0].startswith('#'):
        t = int(w[0][1:])
    elif w[0][0] == 'b' and len(w) == 2 and w[1] in ids:
        vals[t][ids[w[1]]] = w[0][1:]
    elif w[0][0] in '01xz' and w[0][1:] in ids:
        vals[t][ids[w[0][1:]]] = w[0][0]
cur, rows = {}, []
for tt in sorted(vals):
    cur.update(vals[tt])
    rows.append((tt, dict(cur)))
step = 0
for tt, v in rows:
    if tt % 10:
        continue
    cells = []
    for n in want:
        x = v.get(n, '?')
        if len(x) > 16:
            x = hex(int(x, 2)) if set(x) <= {'0', '1'} else x
        cells.append(f'{n}={x}')
    diff = [n for n in ('klr', 'kr', 'rqr', 'rsv') if v.get(n + '_a') != v.get(n + '_b')]
    print(f'{step:3d} ' + ' '.join(cells) + ('  <-- DIFF ' + ','.join(diff) if diff else ''))
    step += 1
