"""Validacao estatica do pack e do .mcpack. Uso: validate_pack.py <pack/> <arquivo.mcpack>. Saida !=0 se falhar.
Nao substitui teste no Minecraft/dispositivo."""
import sys, os, re, json, uuid, zipfile
sys.path.insert(0, os.path.dirname(__file__))
import jsonc
PACK, MCPACK = sys.argv[1], sys.argv[2]
REF = sys.argv[3] if len(sys.argv) > 3 else None  # resource_pack oficial (opcional): ativa comparacoes com o original
errs = []
bad = set()
def E(m): errs.append(m)
def ok_uuid(u):
    try: x = uuid.UUID(u); return x.version == 4 and str(x) == u.lower()
    except Exception: return False
BAD = re.compile(r"(\.DS_Store|Thumbs\.db|\.tmp$|\.bak|\.new$|~$|\.orig$|\.git)")

files = sorted(os.path.relpath(os.path.join(r, f), PACK).replace(os.sep, "/") for r, _, fs in os.walk(PACK) for f in fs)
for f in files:
    if BAD.search(f): E(f"arquivo indesejado: {f}")
    if f.endswith(".json"):
        try: json.load(open(os.path.join(PACK, f), encoding="utf-8"))  # estrito: sem comentarios/virgulas finais
        except Exception as e: E(f"JSON invalido {f}: {e}"); bad.add(f)
# manifest
m = json.load(open(f"{PACK}/manifest.json"))
h = m["header"]
if m.get("format_version") != 2: E("format_version != 2")
for k in ("name", "description", "uuid", "version", "min_engine_version"):
    if k not in h: E(f"header sem {k}")
uu = [h["uuid"]] + [x["uuid"] for x in m["modules"]]
if not all(ok_uuid(u) for u in uu): E("UUID invalido (precisa v4 minusculo)")
if len(set(uu)) != len(uu): E("UUIDs repetidos")
for v in (h["version"], h["min_engine_version"]) + tuple(x["version"] for x in m["modules"]):
    if not (len(v) == 3 and all(isinstance(i, int) and i >= 0 for i in v)): E(f"versao invalida {v}")
if [x["type"] for x in m["modules"]] != ["resources"]: E("modulos devem ser apenas 'resources'")
if "dependencies" in m: E("dependencias externas nao permitidas na v1")
if not os.path.isfile(f"{PACK}/pack_icon.png"): E("pack_icon.png ausente")
# subpacks
sp = m.get("subpacks", [])
names = [s["folder_name"] for s in sp]
if len(set(names)) != len(names) or len({s["name"] for s in sp}) != len(sp): E("subpacks duplicados")
for s in sp:
    if s["folder_name"] != "vanilla" and not os.path.isdir(f"{PACK}/subpacks/{s['folder_name']}/textures"): E(f"subpack sem textures: {s['folder_name']}")
for d in os.listdir(f"{PACK}/subpacks") if os.path.isdir(f"{PACK}/subpacks") else []:
    if d not in names: E(f"pasta de subpack nao declarada: {d}")
# fog de agua (so a secao water; ceu/clima ficam vanilla)
for f in files:
    if f.startswith("fogs/") and f not in bad:
        d = json.load(open(f"{PACK}/{f}"))["minecraft:fog_settings"]
        if not d["description"]["identifier"].startswith("minecraft:fog_"): E(f"{f}: identificador fog inesperado")
        for k in ("air", "weather"):  # ceu/clima = vanilla (gerados do oficial; aqui so barra os valores da v0.1.0)
            if d["distance"].get(k, {}).get("fog_end") in (32.0, 48.0, 64.0, 28.8, 43.2, 57.6): E(f"{f}:{k} parece fog curto da v0.1.0")
        w = d["distance"].get("water", {})
        if w.get("fog_end") != 128.0 or w.get("fog_start") != 32.0: E(f"{f}: fog de agua inesperado")
if any(f.startswith("subpacks/") and "/fogs/" in f for f in files): E("fog em subpack: removido na v0.2.0")
# biomes_client
bc = json.load(open(f"{PACK}/biomes_client.json"))["biomes"]
if any(v.get("water_surface_transparency", 0.4) != 0.4 for v in bc.values()): E("biomes_client: opacidade de agua inconsistente")
# particulas: todas neutralizadas
ids = set()
for f in files:
    if f.startswith("particles/") and f not in bad:
        pe = json.load(open(f"{PACK}/{f}"))["particle_effect"]; p = pe["description"]
        if p["identifier"] in ids: E(f"particula duplicada {p['identifier']}")
        ids.add(p["identifier"])
        if not p["identifier"].startswith("minecraft:"): E(f"{f}: identificador")
        t = p["basic_render_parameters"]
        if "texture" not in t or "material" not in t: E(f"{f}: render params")
        if pe["components"].get("minecraft:emitter_rate_manual", {}).get("max_particles") != 0: E(f"{f}: max_particles != 0")
# imagens
from PIL import Image
import gen_pack as G, ore_border as OO, inventory as INV, item_redraw as RD
def img(f): return Image.open(f"{PACK}/{f}")
CONTRATO = ["vanilla", "texturas_leves", "texturas_leves_minerios", "minerios"]  # contrato estavel (docs/SUBPACKS.md)
if names != CONTRATO: E(f"subpacks fora do contrato estavel: {names}")
for f in files:
    if not f.endswith((".png", ".tga")) or f == "pack_icon.png": continue
    if f.startswith("textures/particle/") and img(f).convert("RGBA").getchannel("A").getextrema() != (0, 0): E(f"{f}: nao esta transparente")
    if "textures/items/" in f and (not f.startswith("subpacks/") or f.split("/")[1] in ("vanilla", "minerios")): E(f"{f}: ferramentas/itens originais na base, no Vanilla e no Visual (8x8 so nos subpacks Performance)")
    if f.startswith("textures/blocks/") or f.startswith("textures/terrain"): E(f"{f}: texturas de bloco so em subpacks")
sp_files = {n: sorted(f.split("/", 2)[2] for f in files if f.startswith(f"subpacks/{n}/")) for n in names}
for n, fl in sp_files.items():
    if any(not (x.startswith("textures/") or x == "LEIA-ME.txt") for x in fl): E(f"{n}: so textures/ (e LEIA-ME no vanilla) e permitido")
if sp_files.get("vanilla") != ["LEIA-ME.txt"]: E("vanilla deve conter apenas LEIA-ME.txt")
tb = lambda n: [x for x in sp_files.get(n, []) if x != "LEIA-ME.txt"]
if sorted(tb("texturas_leves")) != sorted(tb("texturas_leves_minerios")): E("Performance e Performance+Minerios devem ter os mesmos arquivos")
COV = {}
if REF:
    inv = INV.inventory(REF); byp = {it["path"]: it for it in inv}
    conv = {it["path"] for it in inv if it["convert"]}; ores = {it["path"] for it in inv if it["ore"]}
    # --- cobertura: tudo que o inventario oficial marca como convertivel precisa estar no Performance (descoberta automatica, sem lista manual)
    for n in ("texturas_leves", "texturas_leves_minerios"):
        have = set(tb(n))
        for x in sorted(conv - have): E(f"{n}: recurso oficial convertivel NAO convertido: {x}")
        for x in sorted(have - conv): E(f"{n}: arquivo fora do inventario/excecao: {x}")
    if set(tb("minerios")) != ores: E(f"Visual deve conter exatamente os {len(ores)} minerios do inventario")
    def ore_args(rel):
        bp = G.ore_base(rel); return OO.process(Image.open(f"{REF}/{rel}"), Image.open(f"{REF}/{bp}") if bp else None, G.halve)
    def ring_ok(tag, got, exp_interior, size):
        """contorno so no perimetro da face: pixels fora do anel iguais ao interior sem contorno; alfa intacto"""
        rg = set(OO.ring(size)); gp, ep = got.load(), exp_interior.load()
        if got.size != exp_interior.size: E(f"{tag}: tamanho"); return
        for y in range(size[1]):
            for x in range(size[0]):
                if (x, y) not in rg and gp[x, y] != ep[x, y]: E(f"{tag}: pixel interior alterado em ({x},{y}) (contorno nos fragmentos? so o perimetro da face pode mudar)"); return
                if gp[x, y][3] != ep[x, y][3]: E(f"{tag}: alfa alterado"); return
        if all(gp[p] == ep[p] for p in rg): E(f"{tag}: sem contorno no perimetro")
    for n in names:
        for x in tb(n):
            if x not in byp: continue
            it = byp[x]; got = Image.open(f"{PACK}/subpacks/{n}/{x}").convert("RGBA"); vi = Image.open(f"{REF}/{x}").convert("RGBA"); w, h = vi.size; tag = f"{n}/{x}"
            if it["ore"]:
                r = ore_args(x)
                if n == "minerios":
                    if list(got.getdata()) != list(r["o16_b"].getdata()): E(f"{tag}: difere do Ore Border 16x16 esperado")
                    ring_ok(tag, got, vi, vi.size)
                    rc = {got.getpixel(p)[:3] for p in OO.ring(vi.size)}
                    if len(rc) != 1: E(f"{tag}: o contorno deve ter uma unica cor ({len(rc)})")
                elif n == "texturas_leves":
                    if list(got.getdata()) != list(r["o8"].getdata()): E(f"{tag}: minerio 8x8 difere do esperado")
                    if got.size != (w // 2, h // 2): E(f"{tag}: tamanho {got.size}")
                else:
                    if list(got.getdata()) != list(r["o8_b"].getdata()): E(f"{tag}: Ore Border 8x8 difere do esperado")
                    ring_ok(tag, got, r["o8"], r["o8"].size)
                continue
            if n == "minerios": E(f"{tag}: Visual so pode ter minerios"); continue
            if got.size != (w // 2, h // 2): E(f"{tag}: tamanho {got.size} != {(w // 2, h // 2)} (8x8 efetivo, mesma proporcao)"); continue
            exp, metodo = G.expected(it, REF)
            if list(got.getdata()) != list(exp.getdata()): E(f"{tag}: difere do esperado ({metodo})")
            if metodo.startswith("redesenho"): continue
            sv, sg = vi.load(), got.load(); bad_px = None
            for yy in range(h // 2):
                for xx in range(w // 2):
                    c = [sv[2 * xx + i, 2 * yy + j] for i in (0, 1) for j in (0, 1)]
                    if all(p[3] in (0, 255) for p in c) and sg[xx, yy][3] != (255 if sum(p[3] == 255 for p in c) >= 2 else 0): bad_px = f"alfa/mascara de tinta alterado em ({xx},{yy})"
                    elif sg[xx, yy][:3] == (0, 0, 0) and sg[xx, yy][3] == 0 and sum(p[3] == 0 for p in c) >= 2 and any(p[3] == 0 and p[:3] != (0, 0, 0) for p in c): bad_px = f"RGB de alfa 0 zerado em ({xx},{yy}) (regressao da grama)"
                    if bad_px: break
                if bad_px: break
            if bad_px: E(f"{tag}: {bad_px}")
            if x == "textures/blocks/grass_side.tga":  # lateral: terra (alfa 0) mantem cor; grama (alfa 255) mantem mascara
                dv = [p[:3] for p in vi.getdata() if p[3] == 0]; dg = [p[:3] for p in got.getdata() if p[3] == 0]
                mv = [sum(c[k] for c in dv) / len(dv) for k in range(3)]; mg = [sum(c[k] for c in dg) / len(dg) for k in range(3)]
                if max(abs(a - b) for a, b in zip(mv, mg)) > 12: E(f"{tag}: cor media da terra mudou {mv} -> {mg}")
                if not any(p[3] == 255 for p in got.getdata()): E(f"{tag}: sem mascara de grama")
    # --- animacoes: tira de quadros quadrados continua com altura multipla da largura apos a reducao
    for e in json.load(open(f"{PACK}/textures/flipbook_textures.json")):
        fp = e["flipbook_texture"]
        for ext in (".png", ".tga"):
            rel = fp + ext
            if rel in conv and rel in set(tb("texturas_leves")):
                w0, h0 = byp[rel]["w"], byp[rel]["h"]; w1, h1 = Image.open(f"{PACK}/subpacks/texturas_leves/{rel}").size
                if (h0 % w0 == 0) and (h1 % w1 != 0 or h1 // w1 != h0 // w0): E(f"{rel}: tira animada com quadros quebrados apos a reducao ({w1}x{h1})")
    # --- faces do mesmo bloco: nenhuma pode ter ficado com resolucao diferente por causa da reducao
    mixed, unconv, mixed0 = INV.face_report(REF, inv)
    new_mixed = sorted(set(mixed) - set(mixed0))
    if new_mixed: E(f"blocos com faces de resolucoes diferentes criadas pela reducao: {new_mixed}")
    COV = {"recursos": len(inv), "convertiveis": len(conv), "convertidos": len(set(tb("texturas_leves")) & conv), "excecoes": [it["path"] for it in inv if not it["convert"]],
           "blocos_com_face_nao_convertida": unconv, "blocos_faces_mistas_vanilla": len(mixed0), "minerios": len(ores)}
# cristal oficial: arquivo original intacto no repositorio (hash)
import hashlib
cr = os.path.join(os.path.dirname(os.path.abspath(PACK)), "assets", "official", "avalon_crystal.png")
if os.path.exists(cr):
    if hashlib.sha256(open(cr, "rb").read()).hexdigest() != "f7296df5f606ccfcff1793e4164242f9c9dee0c5ec4bed4f8bf683bdb1c6f989": E("cristal oficial foi alterado!")
else: E("assets/official/avalon_crystal.png ausente")
# flipbook
fb = json.load(open(f"{PACK}/textures/flipbook_textures.json"))
tiles = set()
for e in fb:
    if "flipbook_texture" not in e or "atlas_tile" not in e: E("flipbook sem chaves")
    if e.get("ticks_per_frame", 0) < 100000: E(f"flipbook nao congelado: {e['atlas_tile']}")
    if len(e.get("frames", [0])) != 1: E(f"flipbook com varios frames: {e['atlas_tile']}")
    k = (e["atlas_tile"], e.get("atlas_index"), e.get("atlas_tile_variant"))
    if k in tiles: E(f"flipbook duplicado {k}")
    tiles.add(k)
# HUD de durabilidade (JSON UI): referencias internas consistentes. Validacao estatica; nao prova comportamento no jogo.
def _j(r): return json.load(open(f"{PACK}/{r}", encoding="utf-8")) if os.path.exists(f"{PACK}/{r}") else None
_defs, _hud, _dur = _j("ui/_ui_defs.json"), _j("ui/hud_screen.json"), _j("ui/avalon_durabilidade.json")
if not (_defs and _hud and _dur): E("HUD de durabilidade: ui/_ui_defs.json, hud_screen.json ou avalon_durabilidade.json ausente")
else:
    for d in _defs.get("ui_defs", []):
        if not os.path.exists(f"{PACK}/{d}"): E(f"ui_defs aponta para arquivo inexistente: {d}")
    if _defs.get("ui_defs") != ["ui/avalon_durabilidade.json"]: E("ui_defs deve listar so ui/avalon_durabilidade.json")
    ns = _dur.get("namespace")
    refs = [v for c in _hud["root_panel"]["modifications"] for v in (c["value"] if isinstance(c["value"], list) else [c["value"]]) for v in v]
    for r in refs:
        n, _, tgt = r.partition("@")
        if "." not in tgt or tgt.split(".")[0] != ns or tgt.split(".")[1] not in _dur: E(f"hud_screen referencia controle inexistente: {r}")
    fac = _dur["conteudo"]["controls"][0]["hotbar"]["factory"]["control_name"]
    if fac.split(".")[1] not in _dur or fac.split(".")[0] != ns: E(f"factory aponta para controle inexistente: {fac}")
    if _dur["conteudo"]["controls"][0]["hotbar"].get("collection_name") != "hotbar_items": E("HUD deve ler hotbar_items")
    if "#item_durability_current_amount" not in json.dumps(_dur) or "#slot_selected" not in json.dumps(_dur): E("HUD sem bindings de durabilidade/slot selecionado")
# agua: igual ao oficial exceto caustics desligado (ondas ja desligadas no oficial)
_w, _wo = _j("water/water.json"), json.load(open(f"{REF}/water/water.json", encoding="utf-8")) if REF and os.path.exists(f"{REF}/water/water.json") else None
if _w is None: E("water/water.json ausente")
elif _wo is not None:
    _e = json.loads(json.dumps(_wo)); _e["minecraft:water_settings"]["caustics"]["enabled"] = False
    if _w != _e: E("water/water.json difere do oficial alem de caustics=false")
if _w and (_w["minecraft:water_settings"]["caustics"]["enabled"] or _w["minecraft:water_settings"]["waves"]["enabled"]): E("agua: caustics/ondas devem estar desligados")
# mcpack
with zipfile.ZipFile(MCPACK) as z:
    if z.testzip() is not None: E("zip corrompido")
    zn = sorted(z.namelist())
    if zn != files: E(f"conteudo do mcpack difere de pack/ ({len(zn)} vs {len(files)})")
    if "manifest.json" not in zn: E("manifest.json fora da raiz")
    if any(n.startswith("/") or ".." in n.split("/") or "\\" in n for n in zn): E("caminho inseguro no zip")
print("COBERTURA", COV)
print(f"arquivos={len(files)} particulas={len(ids)} flipbook={len(fb)} subpacks={names}")
if errs:
    print("FALHAS:"); [print(" -", x) for x in errs]; sys.exit(1)
print("VALIDACAO ESTATICA OK")
