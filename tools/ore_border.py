"""Ore Borders: contorno de ~1 px no PERIMETRO EXTERNO da face do bloco de minerio (quadrado inteiro da textura), nao nos fragmentos.
Cor do contorno = cor dos pixels mais contrastantes da propria textura (identidade do minerio), derivada automaticamente.
O interior nunca e alterado pelo contorno. Sem overlay, particula, brilho ou luz. Alfa preservado."""
from PIL import Image

TOL, TOL_LOW, MIN_MASK = 26.0, 14.0, 30   # mascara de fragmentos: SO usada para reduzir 16->8 sem borrar o minerio (nao para desenhar contorno)
TOP_FRAC = 0.35     # fracao dos pixels mais contrastantes que define a cor do contorno
MIN_LUM_GAP = 45    # contraste minimo de luminancia entre o contorno e a face
BLEND8 = 0.75       # 8x8: 1 px = 12,5% da face (no 16x16 = 6,25%); mistura 75% cor + 25% original para nao pesar

def _d(a, b): return sum((x - y) ** 2 for x, y in zip(a[:3], b[:3])) ** 0.5
def _lum(c): return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]

def mineral_mask(ore, base):
    pal = set(base.convert("RGB").getdata()); w, h = ore.size; px = ore.convert("RGB").load()
    for tol in (TOL, TOL_LOW):
        m = {(x, y) for y in range(h) for x in range(w) if min(_d(px[x, y], c) for c in pal) > tol}
        if len(m) >= MIN_MASK: break
    return m

def border_color(ore):
    """Media dos TOP_FRAC pixels mais distantes da cor mediana da face; empurra a luminancia se ficar parecida com a face."""
    px = list(ore.convert("RGB").getdata()); n = len(px)
    med = tuple(sorted(p[i] for p in px)[n // 2] for i in range(3))
    top = sorted(px, key=lambda p: -_d(p, med))[: max(1, int(n * TOP_FRAC))]
    sat = lambda p: (max(p) - min(p)) / max(max(p), 1)
    vivid = [p for p in top if sat(p) > 0.4]  # minerios coloridos: so os pixels saturados (evita lavar a cor com a pedra)
    if len(vivid) >= 6: top = vivid
    col = tuple(round(sum(p[i] for p in top) / len(top)) for i in range(3))
    gap = _lum(col) - _lum(med)
    if abs(gap) < MIN_LUM_GAP:
        k = 0.45 if gap <= 0 else 1.0
        col = tuple(max(0, min(255, round(c * 0.45))) for c in col) if gap <= 0 else tuple(min(255, round(c + (255 - c) * 0.55)) for c in col)
    return col

def ring(size):
    w, h = size
    return [(x, y) for y in range(h) for x in range(w) if x in (0, w - 1) or y in (0, h - 1)]

def draw_border(im, color, blend=1.0):
    out = im.convert("RGBA").copy(); px = out.load()
    for p in ring(out.size):
        o = px[p]; px[p] = tuple(round(c * blend + o[i] * (1 - blend)) for i, c in enumerate(color)) + (o[3],)
    return out

def reduce8(ore, mask):
    """16->8 por celula 2x2: celula e mineral se >=2 de 4 pixels sao mineral; cor = media do grupo majoritario (nao borra fragmento com fundo)."""
    o = ore.convert("RGBA").load(); out = Image.new("RGBA", (8, 8)); op = out.load()
    for cy in range(8):
        for cx in range(8):
            cell = [(2 * cx + i, 2 * cy + j) for i in (0, 1) for j in (0, 1)]
            mn = [p for p in cell if p in mask]; bg = [p for p in cell if p not in mask]
            grp = mn if len(mn) >= 2 else (bg or mn)
            op[cx, cy] = tuple(round(sum(o[p][i] for p in grp) / len(grp)) for i in range(3)) + (255,)
    return out

def process(ore, base=None, halve=None):
    """base: textura-base (stone/deepslate/netherrack) p/ reduzir 8x8 preservando fragmentos; sem base usa halve(ore)."""
    col = border_color(ore)
    o8 = reduce8(ore, mineral_mask(ore, base)) if base is not None else halve(ore)
    return {"o16": ore.convert("RGBA"), "o16_b": draw_border(ore, col), "o8": o8, "o8_b": draw_border(o8, col, BLEND8), "color": col}
