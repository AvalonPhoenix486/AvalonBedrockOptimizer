"""Redesenhos 8x8 para icones em que a reducao automatica fica ilegivel. Cada funcao devolve a imagem 8x8 ou None (usa a reducao automatica).
As cores sempre saem da textura oficial correspondente (nenhuma cor inventada)."""
import os, re
from PIL import Image
import item_reduce as IR

def _opaque(im): return [p for p in im.convert("RGBA").getdata() if p[3] >= 128]
def _lum(c): return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]

CHAIN = ["DLD", "D.D", ".D.", "DLD", "D.D", ".D.", "DLD", "D.D"]  # elo vazado de 3 px de largura, alternando; 8 linhas
def chain(orig, ref):
    px = sorted(_opaque(orig), key=_lum); n = len(px)
    D = px[max(0, n // 8)][:3] + (255,); L = px[min(n - 1, n * 7 // 8)][:3] + (255,)
    out = Image.new("RGBA", (8, 8)); o = out.load()
    for y, row in enumerate(CHAIN):
        for i, ch in enumerate(row):
            if ch != ".": o[3 + i, y] = D if ch == "D" else L
    return out

MAX_DOTS = 3

def tipped_arrow(rel, orig, ref):
    """flecha 8x8 = reducao da flecha oficial (arrow.png) + pontos da pocao nas celulas onde a flecha com pocao difere da flecha comum."""
    base_p = os.path.join(ref, "textures/items/arrow.png"); name = os.path.basename(rel)
    if name == "tipped_arrow_head.png":  # camada so de particulas: celulas com qualquer pixel opaco
        out = Image.new("RGBA", (8, 8)); o = out.load(); s = orig.convert("RGBA").load()
        for y in range(8):
            for x in range(8):
                c = [s[2 * x + i, 2 * y + j] for i in (0, 1) for j in (0, 1) if s[2 * x + i, 2 * y + j][3] >= 128]
                if c: o[x, y] = tuple(round(sum(p[k] for p in c) / len(c)) for k in range(3)) + (255,)
        return out
    base = Image.open(base_p).convert("RGBA"); out = IR.reduce_item(base); o = out.load(); s = orig.convert("RGBA").load(); b = base.load()
    cand = []
    for y in range(8):
        for x in range(8):
            if o[x, y][3]: continue
            d = [s[2 * x + i, 2 * y + j] for i in (0, 1) for j in (0, 1) if s[2 * x + i, 2 * y + j][3] >= 128 and s[2 * x + i, 2 * y + j] != b[2 * x + i, 2 * y + j]]
            if d: cand.append((len(d), y, x, tuple(round(sum(p[k] for p in d) / len(d)) for k in range(3)) + (255,)))
    for _, y, x, c in sorted(cand, key=lambda t: (-t[0], t[1], t[2]))[:MAX_DOTS]: o[x, y] = c  # so as celulas mais densas: 8x8 nao comporta mais pontos sem poluir a flecha
    return out

BOTTLE = {  # O contorno de vidro, L liquido, C rolha, H brilho; '.' transparente
    "normal": ["...CC...", "...OO...", "..OLLO..", ".OLHLLO.", ".OLLLLO.", ".OLLLLO.", "..OLLO..", "...OO..."],
    "splash": ["....CC..", "...CC...", "..OO....", ".OLLLO..", ".OHLLLO.", ".OLLLLO.", "..OLLO..", "...OO..."],
    "lingering": ["........", "..C..C..", "...OO...", "..OLLO..", ".OLHLLO.", ".OLLLLO.", "..OLLO..", "...OO..."],
}
def potion(rel, orig, ref):
    """frasco 8x8 (modelo por familia normal/splash/lingering). Cores: rolha e vidro do frasco vazio oficial; liquido = media dos pixels que diferem do frasco vazio."""
    name = os.path.basename(rel); fam = "splash" if "splash" in name else "lingering" if "lingering" in name else "normal"
    emp_p = os.path.join(ref, "textures/items/potion_bottle_%s.png" % ("empty" if fam == "normal" else "splash" if fam == "splash" else "lingering"))
    emp = Image.open(emp_p).convert("RGBA") if os.path.exists(emp_p) else Image.open(os.path.join(ref, "textures/items/potion_bottle_empty.png")).convert("RGBA")
    ep = [p for p in emp.getdata() if p[3] >= 128]
    cork = [p for p in ep if p[0] > p[2] + 40]; glass = [p for p in ep if p[2] >= p[0] + 20]
    mean = lambda ps: tuple(round(sum(p[k] for p in ps) / len(ps)) for k in range(3)) + (255,)
    C = mean(cork) if cork else (170, 90, 60, 255); O = mean(glass) if glass else (140, 170, 220, 255)
    eb, ob = emp.load(), orig.convert("RGBA").load()
    liq = [ob[x, y] for y in range(16) for x in range(16) if ob[x, y][3] >= 128 and ob[x, y] != eb[x, y] and ob[x, y][2] >= ob[x, y][0] - 10 or (ob[x, y][3] >= 128 and ob[x, y] != eb[x, y] and abs(ob[x, y][0] - eb[x, y][0]) > 40)]
    L = mean(liq) if liq else None
    H = tuple(min(255, c + 60) for c in L[:3]) + (255,) if L else None
    out = Image.new("RGBA", (8, 8)); o = out.load()
    for y, row in enumerate(BOTTLE[fam]):
        for x, ch in enumerate(row):
            if ch == "C": o[x, y] = C
            elif ch == "O": o[x, y] = O
            elif ch in "LH" and L: o[x, y] = L if ch == "L" else H
    return out

def redraw(rel, orig, ref):
    """rel: 'textures/items/....png'. Retorna (imagem, rotulo) ou None."""
    name = os.path.basename(rel)
    if rel.startswith("textures/items/") and re.fullmatch(r"(\w+_)?chain\.png", name): return chain(orig, ref), "redesenho:corrente"
    if re.fullmatch(r"potion_bottle_\w+\.png", name) and rel.startswith("textures/items/") and "overlay" not in name: return potion(rel, orig, ref), "redesenho:frasco-de-pocao"
    if re.fullmatch(r"tipped_arrow(_\w+)?\.png", name) and rel.startswith("textures/items/"): return tipped_arrow(rel, orig, ref), "redesenho:flecha-com-pocao"
    return None
