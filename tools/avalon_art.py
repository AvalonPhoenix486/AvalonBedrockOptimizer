"""Ferramentas Avalon: sprites redesenhados (nao reduzidos) em 16x16, pegada de 12x12 px centrada.
Corpo 10x10 em ASCII + contorno automatico de 1 px. Original do projeto (nao deriva de textura de terceiros)."""
from PIL import Image

# H=cabeca base h=luz d=sombra w=cabo v=cabo escuro (vinho) p=roxo g=guarda/detalhe  .=vazio
SPRITES = {
"sword": [
 "........hH",
 ".......hHd",
 "......hHd.",
 ".....hHd..",
 ".g..hHd...",
 "..ghHd....",
 "...g......",
 "..vpg.....",
 ".vw.g.....",
 "p.........",
],
"pickaxe": [
 "..hHHHHd..",
 ".hHd..dHd.",
 "hHd....dHd",
 "Hd....w.Hd",
 "d....w..Hd",
 "....w....d",
 "...v......",
 "..w.......",
 ".v........",
 "p.........",
],
"axe": [
 "...hHHd...",
 "..hHHHHd..",
 "..hHHHHHd.",
 "...hHwHHd.",
 ".....wd...",
 "....w.....",
 "...v......",
 "..w.......",
 ".v........",
 "p.........",
],
"shovel": [
 "......hHd.",
 ".....hHHHd",
 ".....hHHHd",
 "......HHd.",
 ".....w....",
 "....w.....",
 "...v......",
 "..w.......",
 ".v........",
 "p.........",
],
"hoe": [
 "...hHHHd..",
 "..hH...Hd.",
 "......wHd.",
 "......w...",
 ".....w....",
 "....v.....",
 "...w......",
 "..v.......",
 ".w........",
 "p.........",
],
}
# materiais: (luz, base, sombra)
MAT = {
 "wood": ("#b08a52", "#8a6a3a", "#5e4524"), "stone": ("#b4b4b4", "#8c8c8c", "#5e5e5e"),
 "copper": ("#f0a070", "#d0703c", "#8c4426"), "iron": ("#f0f0f0", "#c4c4c4", "#8a8a8a"),
 "gold": ("#fff08a", "#f2c230", "#b07a14"), "diamond": ("#9ff5f0", "#3cd6d0", "#1c8c9a"),
 "netherite": ("#6d6270", "#463e4a", "#2a242d"),
}
HANDLE = {"w": "#a24a66", "v": "#6e2c46", "p": "#b57cf0"}  # vinho + roxo Avalon
OUTLINE = "#1a0f20"

def rgb(h): return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))

def render(tool, mat):
    L, B, D = MAT[mat]
    pal = {"h": L, "H": B, "d": D, "g": D if mat != "wood" else "#5e4524", **HANDLE}
    body = SPRITES[tool]
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); px = im.load(); o = 3  # corpo em (3..12): pegada 12x12 com contorno
    for y, row in enumerate(body):
        for x, c in enumerate(row):
            if c != ".": px[x + o, y + o] = rgb(pal[c]) + (255,)
    filled = {(x, y) for y in range(16) for x in range(16) if px[x, y][3]}
    for (x, y) in filled:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                n = (x + dx, y + dy)
                if 0 <= n[0] < 16 and 0 <= n[1] < 16 and n not in filled: px[n] = rgb(OUTLINE) + (255,)
    return im

NAMES = {"wood": "wood", "stone": "stone", "copper": "copper", "iron": "iron", "gold": "gold", "diamond": "diamond", "netherite": "netherite"}
if __name__ == "__main__":
    import sys
    tools = list(SPRITES); mats = list(MAT); S = 8
    sheet = Image.new("RGBA", (len(mats) * 16 * S + 16, len(tools) * 16 * S + 16), (50, 40, 70, 255))
    for j, t in enumerate(tools):
        for i, m in enumerate(mats):
            sheet.alpha_composite(render(t, m).resize((16 * S, 16 * S), Image.NEAREST), (8 + i * 16 * S, 8 + j * 16 * S))
    sheet.save(sys.argv[1] if len(sys.argv) > 1 else "/tmp/tools_preview.png")
