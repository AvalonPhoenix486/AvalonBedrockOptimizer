"""Simplificacao seletiva de texturas SEM mudar tamanho: reduz paleta (mediancut por grupo), preserva o canal alfa
exatamente (em TGA o alfa e mascara de tinta de bioma, nao transparencia) e mantem a faixa de luminancia."""
from PIL import Image, ImageFilter

def _lum(c): return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]

def _quant(pixels, n):
    """pixels: lista de (r,g,b) -> paleta de n cores (mediancut) com a faixa de luminancia original."""
    if len(set(pixels)) <= n: return {p: p for p in set(pixels)}
    tmp = Image.new("RGB", (len(pixels), 1)); tmp.putdata(pixels)
    q = tmp.quantize(colors=n, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    pal = q.getpalette()[: 3 * n]; idx = list(q.getdata())
    cols = [tuple(pal[3 * i: 3 * i + 3]) for i in range(n)]
    lo, hi = min(map(_lum, pixels)), max(map(_lum, pixels))
    used = sorted({i for i in idx}, key=lambda i: _lum(cols[i])); l0, l1 = _lum(cols[used[0]]), _lum(cols[used[-1]])
    def fix(c):  # estica a luminancia das cores da paleta para cobrir a faixa original (evita perda de contraste)
        if l1 - l0 < 1: return c
        t = (_lum(c) - l0) / (l1 - l0); target = lo + t * (hi - lo); k = target / max(_lum(c), 1)
        return tuple(max(0, min(255, round(v * k))) for v in c)
    return {p: fix(cols[i]) for p, i in zip(pixels, idx)}

def simplify(im, n, groups=None, smooth=False):
    """groups: None (todos os pixels com alfa>0 ou, se 'mask', todos), 'mask' (TGA mascara: grupos alfa==0 e alfa>0 separados)."""
    im = im.convert("RGBA"); px = im.load(); w, h = im.size
    pts = [(x, y) for y in range(h) for x in range(w)]
    if groups == "mask": parts = [[p for p in pts if px[p][3] == 0], [p for p in pts if px[p][3] > 0]]
    else: parts = [[p for p in pts if px[p][3] > 0]]
    out = im.copy(); op = out.load()
    for part in parts:
        if not part: continue
        rgb = [px[p][:3] for p in part]; m = _quant(rgb, n)
        for p, c in zip(part, rgb): op[p] = m[c] + (px[p][3],)  # alfa intacto
    if smooth:  # une pixels isolados (so em texturas ruidosas), dentro de cada grupo
        for part in parts:
            if not part: continue
            sm = out.convert("RGB").filter(ImageFilter.ModeFilter(3)).load()
            for p in part:
                if sm[p] in {op[q][:3] for q in part}: op[p] = sm[p] + (px[p][3],)
    return out
