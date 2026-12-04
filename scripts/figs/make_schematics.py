"""Vector schematics for the ESL letter (Figs. 1 and 2).

Follows the vector-schematic workflow of the nature-figure skill
(github.com/Yuan1z0825/nature-skills): final-size SVG (1 unit = 1 pt),
live text, one font family (Times New Roman, as in the IEEEtran body),
boxes sized from measured label widths, greyscale with exactly one accent
(muted blue) marking the paper's new component, dashed lines used for one
meaning only (the state feedback in Fig. 2).

Usage: python make_schematics.py <out_dir>
Writes fig_release.{svg,pdf,png} and fig_arch.{svg,pdf,png}.
"""
import sys
from pathlib import Path

from PIL import ImageFont

FONT_DIR = Path('C:/Windows/Fonts')
FAMILY = "'Times New Roman', Times, serif"
COLW = 252.0                      # IEEE single column, 88.9 mm, in pt
INK = '#000000'
GREY = '#BDBDBD'                  # existing parts
ACC_FILL = '#CCDBEE'              # accent: the paper's new component
ACC_LINE = '#2F5597'
SZ = 8.0                          # ordinary text
SZ_S = 7.0                        # secondary text
LW = 0.6                          # outline width
LW_MAIN = 0.9                     # main-path connectors

_fonts = {}


def font(style, size):
    key = (style, size)
    if key not in _fonts:
        name = {'r': 'times.ttf', 'i': 'timesi.ttf', 'b': 'timesbd.ttf'}[style]
        # measure at 100x and scale back for sub-point accuracy
        _fonts[key] = ImageFont.truetype(str(FONT_DIR / name), int(size * 100))
    return _fonts[key]


def width(runs, size):
    """runs: list of (text, style) with style in r, i, sub, isub."""
    w = 0.0
    for text, st in runs:
        sz = max(6.0, size * 0.72) if 'sub' in st else size
        w += font('i' if st.startswith('i') else 'r', sz).getlength(text) / 100.0
    return w


class SVG:
    def __init__(self, w, h):
        self.w, self.h, self.items = w, h, []

    def add(self, s):
        self.items.append(s)

    def rect(self, x, y, w, h, fill='#FFFFFF', stroke=INK, lw=LW, dash=None, gid=None):
        d = f' stroke-dasharray="{dash}"' if dash else ''
        r = (f'<rect x="{x:.2f}" y="{y:.2f}" width="{w:.2f}" height="{h:.2f}" '
             f'fill="{fill}" stroke="{stroke}" stroke-width="{lw}"{d}/>')
        self.add(f'<g id="{gid}">{r}</g>' if gid else r)

    def line(self, pts, lw=LW, dash=None, arrow=False, stroke=INK):
        d = f' stroke-dasharray="{dash}"' if dash else ''
        if dash:
            # Explicit dash segments: some SVG renderers ignore stroke-dasharray.
            import math
            on, off = (float(v) for v in dash.split())
            segs = []
            for (xa, ya_), (xb, yb_) in zip(pts, pts[1:]):
                L = math.hypot(xb - xa, yb_ - ya_)
                ux, uy = (xb - xa) / L, (yb_ - ya_) / L
                t = 0.0
                while t < L:
                    e = min(t + on, L)
                    segs.append(f'M {xa + ux * t:.2f} {ya_ + uy * t:.2f} L {xa + ux * e:.2f} {ya_ + uy * e:.2f}')
                    t = e + off
            self.add(f'<path d="{" ".join(segs)}" fill="none" stroke="{stroke}" stroke-width="{lw}"/>')
        else:
            p = 'M ' + ' L '.join(f'{x:.2f} {y:.2f}' for x, y in pts)
            self.add(f'<path d="{p}" fill="none" stroke="{stroke}" '
                     f'stroke-width="{lw}" stroke-linejoin="miter"/>')
        if arrow:
            (x0, y0), (x1, y1) = pts[-2], pts[-1]
            self.arrowhead(x0, y0, x1, y1, stroke)

    def arrowhead(self, x0, y0, x1, y1, stroke=INK, L=4.2, W=1.7):
        import math
        a = math.atan2(y1 - y0, x1 - x0)
        ca, sa = math.cos(a), math.sin(a)
        p1 = (x1 - L * ca + W * sa, y1 - L * sa - W * ca)
        p2 = (x1 - L * ca - W * sa, y1 - L * sa + W * ca)
        self.add(f'<polygon points="{x1:.2f},{y1:.2f} {p1[0]:.2f},{p1[1]:.2f} '
                 f'{p2[0]:.2f},{p2[1]:.2f}" fill="{stroke}" stroke="none"/>')

    def text(self, x, y, runs, size=SZ, anchor='middle', fill=INK):
        """Rich text as separate live <text> runs; y is the baseline."""
        w = width(runs, size)
        cx = x - w / 2 if anchor == 'middle' else (x - w if anchor == 'end' else x)
        for t, st in runs:
            sz = max(6.0, size * 0.72) if 'sub' in st else size
            yy = y + (size * 0.22 if 'sub' in st else 0)
            it = ' font-style="italic"' if st.startswith('i') else ''
            # Renderers strip leading blanks in <text>; position past them.
            lead = len(t) - len(t.lstrip(' '))
            tx = cx + (width([(' ' * lead, st)], size) if lead else 0.0)
            t_esc = t.lstrip(' ').replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
            if t_esc.strip():
                self.add(f'<text x="{tx:.2f}" y="{yy:.2f}" font-family="{FAMILY}" '
                         f'font-size="{sz:.2f}"{it} fill="{fill}">{t_esc}</text>')
            cx += width([(t, st)], size)

    def save(self, path):
        body = '\n'.join(self.items)
        path.write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w:.2f}pt" '
            f'height="{self.h:.2f}pt" viewBox="0 0 {self.w:.2f} {self.h:.2f}">\n'
            f'<rect x="0" y="0" width="{self.w:.2f}" height="{self.h:.2f}" fill="#FFFFFF"/>\n'
            f'{body}\n</svg>\n', encoding='utf-8')


def box(svg, cx, cy, lines, gid, fill='#FFFFFF', stroke=INK, lw=LW, padx=4.0, minw=0.0, minh=0.0):
    """lines: list of (runs, size). Box sized from the widest measured line."""
    w = max(max(width(r, s) for r, s in lines) + 2 * padx, minw)
    lh = [s * 1.18 for _, s in lines]
    h = max(sum(lh) + 6.0, minh)
    x, y = cx - w / 2, cy - h / 2
    svg.rect(x, y, w, h, fill=fill, stroke=stroke, lw=lw, gid=gid)
    base = y + (h - sum(lh)) / 2
    for (runs, s), l in zip(lines, lh):
        base += l
        svg.text(cx, base - s * 0.26, runs, s)
    return (x, y, w, h)


# ---------------------------------------------------------------- Fig. 1
def fig_release(out):
    u = 5.4                                   # pt per cycle
    x0 = 74.0                                 # plot origin
    bh = 10.0                                 # bar height
    rows = [('DLY-WC, AES-128', 7.0), ('DLY-WC, AES-256', 19.0),
            ('HOLD, AES-128', 34.0), ('HOLD, AES-256', 46.0)]
    svg = SVG(COLW, 76.0)
    X = lambda c: x0 + c * u
    for lab, yc in rows:
        svg.text(x0 - 4.0, yc + SZ * 0.33, [(lab, 'r')], SZ, anchor='end')

    def bar(c0, c1, yc, kind, label):
        fill, stroke = {'vic': (GREY, INK), 'pad': (ACC_FILL, ACC_LINE),
                        'cot': ('#FFFFFF', INK)}[kind]
        svg.rect(X(c0), yc - bh / 2, X(c1) - X(c0), bh, fill=fill, stroke=stroke)
        sz = SZ_S if kind == 'pad' else SZ
        svg.text((X(c0) + X(c1)) / 2, yc + sz * 0.33, [(label, 'r')], sz)

    y = [r[1] for r in rows]
    bar(0, 10, y[0], 'vic', 'victim');  bar(10, 20, y[0], 'cot', 'co-tenant')
    bar(0, 14, y[1], 'vic', 'victim');  bar(14, 24, y[1], 'cot', 'co-tenant')
    bar(0, 10, y[2], 'vic', 'victim');  bar(10, 14, y[2], 'pad', 'gated')
    bar(14, 24, y[2], 'cot', 'co-tenant')
    bar(0, 14, y[3], 'vic', 'victim');  bar(14, 24, y[3], 'cot', 'co-tenant')
    # time axis
    ya = 55.0
    svg.line([(X(0), ya), (X(24), ya)])
    for c in range(0, 25, 2):
        svg.line([(X(c), ya), (X(c), ya + 2.2)])
    for c in (0, 10, 14, 20, 24):
        svg.text(X(c), ya + 9.5, [(str(c), 'r')], SZ_S)
    svg.text(X(12), ya + 19.5, [("Cycle after the victim\u2019s grant", 'r')], SZ)
    # braces: release instant varies / is fixed
    def brace(yt, yb, l1, l2):
        xb = X(24) + 4.0
        m = (yt + yb) / 2
        svg.line([(xb, yt), (xb + 2.5, yt + 2.5), (xb + 2.5, m - 2.5), (xb + 5, m),
                  (xb + 2.5, m + 2.5), (xb + 2.5, yb - 2.5), (xb, yb)], lw=0.5)
        svg.text(xb + 7.5, m - 1.2, [(l1, 'r')], SZ_S, anchor='start')
        svg.text(xb + 7.5, m + 7.0, [(l2, 'r')], SZ_S, anchor='start')
    brace(y[0] - bh / 2, y[1] + bh / 2, 'release', 'varies')
    brace(y[2] - bh / 2, y[3] + bh / 2, 'release', 'fixed')
    svg.save(out / 'fig_release.svg')


# ---------------------------------------------------------------- Fig. 2
def fig_arch(out):
    svg = SVG(COLW, 87.0)
    ya, yb = 27.0, 68.0                        # row centres
    # --- main data path, left to right; boxes placed from measured widths
    L_arb = [([('Arbiter', 'r')], SZ), ([('RR, FP, TDM', 'r')], SZ_S)]
    L_rnd = [([('AES round', 'r')], SZ), ([('S, R, M, add ', 'r'), ('K', 'i'), ('j', 'isub')], SZ_S)]
    L_st = [([('State ', 'r'), ('X', 'i')], SZ)]
    L_rsp = [([('Response', 'r')], SZ),
             ([('registers ', 'r'), ('\u00d7', 'r'), ('N', 'i'), ('T', 'isub')], SZ_S)]
    bw = lambda L: max(width(r_, s_) for r_, s_ in L) + 8.0
    r = 5.5                                    # XOR symbol radius
    g, g_out = 8.0, 22.0                       # gaps; wider before the response
    x = 15.0                                   # after the request arrow
    c_arb = x + bw(L_arb) / 2;  x += bw(L_arb) + g
    xr = x + r;                 x += 2 * r + g
    c_rnd = x + bw(L_rnd) / 2;  x += bw(L_rnd) + g
    c_st = x + bw(L_st) / 2;    x += bw(L_st) + g_out
    c_rsp = x + bw(L_rsp) / 2;  x += bw(L_rsp)
    assert x <= COLW - 1.0, x
    arb = box(svg, c_arb, ya, L_arb, 'n:arbiter')
    rnd = box(svg, c_rnd, ya, L_rnd, 'n:round')
    st = box(svg, c_st, ya, L_st, 'n:state')
    rsp = box(svg, c_rsp, ya, L_rsp, 'n:response')
    # XOR (key whitening) drawn as a shape; the font has no circled plus
    svg.add(f'<g id="n:whiten"><circle cx="{xr}" cy="{ya}" r="{r}" fill="#FFFFFF" '
            f'stroke="{INK}" stroke-width="{LW}"/>'
            f'<line x1="{xr - r}" y1="{ya}" x2="{xr + r}" y2="{ya}" stroke="{INK}" stroke-width="{LW}"/>'
            f'<line x1="{xr}" y1="{ya - r}" x2="{xr}" y2="{ya + r}" stroke="{INK}" stroke-width="{LW}"/></g>')
    svg.line([(xr, ya - 15), (xr, ya - r)], arrow=True)
    svg.text(xr + 2.5, ya - 15.5, [('K', 'i'), ('0', 'sub')], SZ_S, anchor='start')

    def right(b): return b[0] + b[2]
    def left(b): return b[0]
    def top(b): return b[1]
    def bot(b): return b[1] + b[3]
    def cx(b): return b[0] + b[2] / 2
    # requests enter at the left edge
    svg.line([(2, ya), (left(arb), ya)], lw=LW_MAIN, arrow=True)
    svg.text((2 + left(arb)) / 2, ya - 3.5, [('req.', 'r')], SZ_S)
    svg.line([(right(arb), ya), (xr - r, ya)], lw=LW_MAIN, arrow=True)
    svg.line([(xr + r, ya), (left(rnd), ya)], lw=LW_MAIN, arrow=True)
    svg.line([(right(rnd), ya), (left(st), ya)], lw=LW_MAIN, arrow=True)
    svg.line([(right(st), ya), (left(rsp), ya)], lw=LW_MAIN, arrow=True)
    svg.text((right(st) + left(rsp)) / 2, ya - 3.5, [('j', 'i'), (' = 14', 'r')], SZ_S)
    # state feedback (the only dashed meaning in this figure)
    yf = top(st) - 9.0
    svg.line([(cx(st), top(st)), (cx(st), yf), (cx(rnd), yf), (cx(rnd), top(rnd))],
             dash='2.2 1.6', arrow=True)
    svg.text((cx(st) + cx(rnd)) / 2, yf - 4.2, [('X', 'i'), ('j', 'isub'), ('\u22121', 'sub')], SZ_S)
    # --- key schedule row
    L_kx = [([('Key expander', 'r')], SZ), ([('60 words; writes', 'r')], SZ_S),
            ([('i', 'i'), (' < 4(', 'r'), ('N', 'i'), ('r', 'isub'), (' + 1)', 'r')], SZ_S)]
    # LUTRAM feeds the round unit at the left third of its bottom side,
    # leaving room under the state register for the commit gate.
    L_rk = [([('Round-key', 'r')], SZ), ([('LUTRAM', 'r')], SZ)]
    c_rk = left(rnd) + rnd[2] / 3
    c_kx = c_rk - bw(L_rk) / 2 - 12.0 - bw(L_kx) / 2
    assert c_kx - bw(L_kx) / 2 >= 2.0, c_kx
    kx = box(svg, c_kx, yb, L_kx, 'n:keyexp')
    rk = box(svg, c_rk, yb, [([('Round-key', 'r')], SZ), ([('LUTRAM', 'r')], SZ)], 'n:rkram', minh=32.0)
    svg.line([(right(kx), yb), (left(rk), yb)], arrow=True)
    svg.line([(cx(rk), top(rk)), (cx(rk), bot(rnd))], arrow=True)
    svg.text(cx(rk) + 2.5, (top(rk) + bot(rnd)) / 2 + 2.5, [('K', 'i'), ('j', 'isub')], SZ_S, anchor='start')
    # --- commit gate: the paper's new component (single accent)
    cg = box(svg, c_st, yb, [([('Commit gate', 'r')], SZ),
                             ([('en: ', 'r'), ('j', 'i'), (' = 1, \u2026, ', 'r'),
                               ('N', 'i'), ('r', 'isub')], SZ_S)],
             'n:commitgate', fill=ACC_FILL, stroke=ACC_LINE, lw=0.9, minh=32.0)
    assert left(cg) - right(rk) >= 5.0, (left(cg), right(rk))
    ctr = box(svg, c_rsp, yb, [([('Counter ', 'r'), ('j', 'i')], SZ), ([('1, 2, \u2026, 14', 'r')], SZ_S)],
              'n:counter', minh=32.0)
    svg.line([(left(ctr), yb), (right(cg), yb)], arrow=True)
    svg.line([(cx(cg), top(cg)), (cx(st), bot(st))], arrow=True, stroke=ACC_LINE, lw=0.9)
    svg.text(cx(cg) + 2.5, (top(cg) + bot(st)) / 2 + 2.5, [('en', 'r')], SZ_S, anchor='start', fill=ACC_LINE)
    svg.save(out / 'fig_arch.svg')


def to_pdf_png(svg_path):
    import fitz
    doc = fitz.open(str(svg_path))
    pdf = fitz.open('pdf', doc.convert_to_pdf())
    pdf.save(str(svg_path.with_suffix('.pdf')))
    pdf[0].get_pixmap(dpi=600).save(str(svg_path.with_suffix('.png')))


if __name__ == '__main__':
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    fig_release(out)
    fig_arch(out)
    for n in ('fig_release', 'fig_arch'):
        to_pdf_png(out / f'{n}.svg')
    print('ok', out)
