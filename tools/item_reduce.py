"""Reducao 16->8 para icones de item: preserva silhueta e contorno escuro (celulas de borda puxam para o pixel mais escuro) e reforca contraste."""
import re
from PIL import Image
EDGE_DARK = 0.5   # peso do pixel mais escuro em celulas de borda (silhueta/contorno)
CONTRAST = 1.15   # reforco de contraste em torno da media do icone (compensa a media de 4 pixels)

def _lum(c): return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]

DETAIL = re.compile(r"(pottery_sherd|banner_pattern|smithing_template|trim_smithing|^harness_|^map_|_pottery_)")  # icones de padrao fino: preservam o pixel mais contrastante da celula

def reduce_item(im, edge_dark=EDGE_DARK, contrast=CONTRAST, detail=0.0):
    im = im.convert("RGBA"); w, h = im.size; assert w % 2 == 0 and h % 2 == 0
    s = im.load(); out = Image.new("RGBA", (w // 2, h // 2)); o = out.load(); vals = []
    allp = [p for p in im.getdata() if p[3] == 255]; gm = [sum(p[k] for p in allp) / max(1, len(allp)) for k in range(3)] if allp else [0, 0, 0]
    for y in range(h // 2):
        for x in range(w // 2):
            c = [s[2 * x + i, 2 * y + j] for i in (0, 1) for j in (0, 1)]
            if all(p[3] in (0, 255) for p in c):
                on = [p for p in c if p[3] == 255]
                if len(on) >= 2:
                    mean = [sum(p[k] for p in on) / len(on) for k in range(3)]
                    if len(on) < 4:  # celula de borda: puxa para o pixel mais escuro (contorno)
                        d = min(on, key=_lum); mean = [m * (1 - edge_dark) + d[k] * edge_dark for k, m in enumerate(mean)]
                    if detail:  # padrao fino: mistura com o pixel da celula mais distante da media do icone
                        far = max(on, key=lambda p: sum((p[k] - gm[k]) ** 2 for k in range(3))); mean = [m * (1 - detail) + far[k] * detail for k, m in enumerate(mean)]
                    o[x, y] = tuple(round(v) for v in mean) + (255,); vals.append(_lum(mean))
                else:
                    off = [p for p in c if p[3] == 0]; o[x, y] = tuple(round(sum(p[k] for p in off) / len(off)) for k in range(3)) + (0,)
            else:
                a = sum(p[3] for p in c); rgb = tuple(round(sum(p[k] * p[3] for p in c) / a) for k in range(3)) if a else (0, 0, 0)
                o[x, y] = rgb + (round(a / 4),); vals.append(_lum(rgb))
    if contrast != 1.0 and vals:
        m = sum(vals) / len(vals)
        for y in range(h // 2):
            for x in range(w // 2):
                p = o[x, y]
                if p[3]: o[x, y] = tuple(max(0, min(255, round(m + (p[k] - m) * contrast))) for k in range(3)) + (p[3],)
    return out


def reduce_for(rel, im):
    """Escolhe o modo pelo nome do arquivo: ceramicas (padrao fino) detail 0.9; demais padroes finos 0.5; resto contorno+contraste."""
    import os
    n = os.path.basename(rel)
    if "pottery_sherd" in n: return reduce_item(im, detail=0.9, contrast=1.35), "item:reducao-detalhe-forte"
    if DETAIL.search(n): return reduce_item(im, detail=0.5), "item:reducao-detalhe"
    return reduce_item(im), "item:reducao-com-contorno"
