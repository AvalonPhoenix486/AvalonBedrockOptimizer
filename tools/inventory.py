"""Inventario dos recursos de textura de BLOCO do resource_pack oficial (descobre tudo no disco; nada de lista manual).
Cruza com terrain_texture.json e blocks.json. Excecoes sao regras automaticas (dimensao) + EXC explicitas, sempre com motivo."""
import os, re, glob, json, sys
sys.path.insert(0, os.path.dirname(__file__))
import jsonc
from PIL import Image
SKIP = re.compile(r"_(mers|normal|heightmap)\.")          # PBR/RTX: nao sao a textura de cor
ENTITY_BLOCKS = ["textures/entity/chest/*.png", "textures/entity/shulker/shulker_*.png"]  # blocos desenhados como entidade (bau, ender, armadilhado, shulker)
EXTRA_ORE = ["ancient_debris_side.png", "ancient_debris_top.png", "gilded_blackstone.png"]  # variantes de minerio sem sufixo _ore
EXC = {}  # excecoes explicitas {caminho: motivo}; vazio = so regras automaticas

def classify(w, h):
    if w % 2 or h % 2: return "dimensao impar (%dx%d): reduzir desalinharia quadros/UV (end_portal/end_gateway usam shader especial)" % (w, h)
    if w < 16 or h < 16: return "ja e pequena (%dx%d): reduzir abaixo de 8 px de largura/altura perderia o desenho" % (w, h)
    return None

def inventory(ref):
    items = []
    for f in sorted(glob.glob(ref + "/textures/blocks/**/*.*", recursive=True)):
        if not f.endswith((".png", ".tga")) or SKIP.search(f): continue
        items.append(("blocks", os.path.relpath(f, ref).replace(os.sep, "/")))
    for f in sorted(glob.glob(ref + "/textures/items/**/*.*", recursive=True)):
        if f.endswith((".png", ".tga")) and not SKIP.search(f): items.append(("items", os.path.relpath(f, ref).replace(os.sep, "/")))
    for pat in ENTITY_BLOCKS:
        for f in sorted(glob.glob(os.path.join(ref, pat))):
            if not SKIP.search(f): items.append(("entity", os.path.relpath(f, ref).replace(os.sep, "/")))
    out = []
    for g, rel in items:
        w, h = Image.open(os.path.join(ref, rel)).size
        reason = EXC.get(rel) or classify(w, h)
        base = os.path.basename(rel)
        ore = g == "blocks" and (base.endswith("_ore.png") or base in EXTRA_ORE)
        out.append({"path": rel, "group": g, "w": w, "h": h, "ore": ore, "convert": reason is None, "reason": reason})
    return out

def atlas_info(ref):
    """terrain_texture.json: quais arquivos de bloco o atlas referencia; blocks.json: faces por bloco."""
    td = jsonc.load(ref + "/textures/terrain_texture.json")["texture_data"]
    paths = {}
    for k, v in td.items():
        tx = v["textures"]; tx = tx if isinstance(tx, list) else [tx]
        paths[k] = [x["path"] if isinstance(x, dict) else x for x in tx]
    faces = {}
    for name, b in jsonc.load(ref + "/blocks.json").items():
        t = b.get("textures") if isinstance(b, dict) else None
        if isinstance(t, str): t = {"all": t}
        if t: faces[name] = {f: k for f, k in t.items() if isinstance(k, str)}
    return paths, faces

def face_report(ref, inv):
    """Para cada bloco: largura efetiva (apos reducao) de cada face; devolve blocos com faces de resolucoes diferentes e blocos com face nao convertida."""
    paths, faces = atlas_info(ref); eff = {}
    for it in inv:
        if it["group"] != "blocks": continue
        eff[os.path.splitext(it["path"])[0]] = (it["w"] // 2 if it["convert"] else it["w"], it["convert"])
    orig = {os.path.splitext(i["path"])[0]: i["w"] for i in inv if i["group"] == "blocks"}
    mixed, unconv, mixed0 = [], [], []
    for name, fs in faces.items():
        ws = set(); w0 = set(); conv = set()
        for key in fs.values():
            for p in paths.get(key, []):
                if p in eff: ws.add(eff[p][0]); w0.add(orig[p]); conv.add(eff[p][1])
        if len(ws) > 1: mixed.append(name)
        if len(w0) > 1: mixed0.append(name)
        if False in conv: unconv.append(name)
    return sorted(mixed), sorted(unconv), sorted(mixed0)

if __name__ == "__main__":
    ref = sys.argv[1]; inv = inventory(ref); paths, _ = atlas_info(ref)
    ref_stems = {p for v in paths.values() for p in v}
    conv = [i for i in inv if i["convert"]]
    mixed, unconv, mixed0 = face_report(ref, inv)
    res = {"total": len(inv), "blocks": sum(i["group"] == "blocks" for i in inv), "entity": sum(i["group"] == "entity" for i in inv),
           "convertiveis": len(conv), "excecoes": [{k: i[k] for k in ("path", "w", "h", "reason")} for i in inv if not i["convert"]],
           "minerios": sorted(i["path"] for i in inv if i["ore"]), "nao_referenciados_no_atlas": sorted(i["path"] for i in inv if i["group"] == "blocks" and os.path.splitext(i["path"])[0] not in ref_stems),
           "blocos_com_faces_de_resolucao_diferente_no_oficial": mixed0, "blocos_com_faces_de_resolucao_diferente_apos_reducao": mixed, "blocos_com_face_nao_convertida": unconv,
           "tamanhos": {f"{w}x{h}": sum(1 for i in inv if (i["w"], i["h"]) == (w, h)) for w, h in sorted({(i["w"], i["h"]) for i in inv})}}
    json.dump(res, open(sys.argv[2], "w"), indent=2, ensure_ascii=False); print({k: (v if not isinstance(v, (list, dict)) else len(v)) for k, v in res.items()})
