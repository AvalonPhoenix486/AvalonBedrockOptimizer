"""Minerios: mascara de fragmentos (pixels que nao pertencem a textura-base), reducao 8x8 por celula e contorno de 1 px
desenhado NA propria textura (sem overlay, brilho, particula ou luz). Toda operacao preserva o alfa oficial (minerios sao opacos)."""
from PIL import Image

TOL = 26.0      # distancia RGB maxima ate uma cor da textura-base para contar como fundo
OUT_K16 = 0.42  # contorno 16x16 = cor media da base * k (escuro e discreto, mesma matiz da base)
OUT_K8 = 0.70   # 8x8: 1 px vale o dobro da area; k maior (mais claro) mantem o contorno discreto (revisado visualmente)

def _d(a, b): return sum((x - y) ** 2 for x, y in zip(a[:3], b[:3])) ** 0.5

TOL_LOW, MIN_MASK = 14.0, 30  # minerio escuro sobre base escura (carvao em ardosia): se <30 px, repete com tolerancia menor

def mineral_mask(ore, base):
    pal = set(base.convert("RGB").getdata()); w, h = ore.size; px = ore.convert("RGB").load()
    for tol in (TOL, TOL_LOW):
        m = {(x, y) for y in range(h) for x in range(w) if min(_d(px[x, y], c) for c in pal) > tol}
        if len(m) >= MIN_MASK: break
    return m

def outline_color(base, k):
    px = list(base.convert("RGB").getdata()); n = len(px)
    return tuple(max(0, min(255, round(sum(p[i] for p in px) / n * k))) for i in range(3))

def draw_outline(im, mask, color):
    """1 px nos vizinhos 4-conectados (nao diagonais) dos fragmentos, so sobre pixels de fundo."""
    out = im.convert("RGBA").copy(); px = out.load(); w, h = out.size
    for (x, y) in mask:
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if 0 <= n[0] < w and 0 <= n[1] < h and n not in mask: px[n] = color + (px[n][3],)
    return out

def reduce8(ore, base, mask):
    """16x16 -> 8x8 por celula 2x2: celula e mineral se >=2 de 4 pixels sao mineral; cor = media do grupo majoritario (sem borrar fragmento com fundo)."""
    o = ore.convert("RGBA").load(); out = Image.new("RGBA", (8, 8)); op = out.load(); m8 = set()
    for cy in range(8):
        for cx in range(8):
            cell = [(2 * cx + i, 2 * cy + j) for i in (0, 1) for j in (0, 1)]
            mn = [p for p in cell if p in mask]; bg = [p for p in cell if p not in mask]
            grp = mn if len(mn) >= 2 else (bg or mn)
            if len(mn) >= 2: m8.add((cx, cy))
            op[cx, cy] = tuple(round(sum(o[p][i] for p in grp) / len(grp)) for i in range(3)) + (255,)
    return out, m8

def process(ore, base):
    """-> dict com 4 variantes: o16 (original), o16_out, o8, o8_out + mascaras"""
    mask = mineral_mask(ore, base); c16 = outline_color(base, OUT_K16); c8 = outline_color(base, OUT_K8)
    o8, m8 = reduce8(ore, base, mask)
    return {"o16": ore.convert("RGBA"), "o16_out": draw_outline(ore, mask, c16), "o8": o8, "o8_out": draw_outline(o8, m8, c8), "mask16": mask, "mask8": m8}
