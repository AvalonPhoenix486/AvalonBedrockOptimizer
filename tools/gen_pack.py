"""Gera pack/ (v0.7.0) a partir dos arquivos oficiais da Mojang (bedrock-samples).
Uso: python3 tools/gen_pack.py <bedrock-samples>/resource_pack <saida pack/>
Fonte pinada: Mojang/bedrock-samples 8f675ac1018d3c170a8cc1027421275c7867ad2b
Requer Pillow (so para texturas). Nenhum arquivo de packs de terceiros e usado.
"""
import sys, os, re, json, shutil, glob, struct, zlib
sys.path.insert(0, os.path.dirname(__file__))
import jsonc, ore_border as ores, inventory as inv_, item_reduce as IR, item_redraw as RD
from PIL import Image

PACK_VERSION = [0, 7, 0]
MIN_ENGINE = [1, 20, 0]  # NAO verificado contra a versao do jogo; v0.1.0 importou no aparelho-alvo (ver docs/COMPATIBILIDADE.md)
UUID_PACK = "5f2b8c1e-3d47-4a9b-9c60-7e1a4d2f8b13"
UUID_MOD = "a94d7e30-1c5b-4f82-b3e6-0d8c2a7f5e49"
FREEZE_TICKS = 1000000
# agua: fog de agua (nao e fog de ceu). Vanilla: fim 60 + transicao escura de 30 s.
WATER_START, WATER_END = 32.0, 128.0
WATER_OPACITY = 0.4  # vanilla 0.65 em biomes_client.json (semantica = opacidade, nao verificada em jogo)
# Contrato estavel dos subpacks (nao renomear/reaproveitar entre versoes): pasta -> (rotulo, texturas 8x8, minerios)
#   minerios: None = originais | "16" = 16x16 com contorno | "8" = 8x8 sem contorno | "8o" = 8x8 com contorno
SUBPACKS = {
    "vanilla": ("Vanilla", False, None),
    "texturas_leves": ("Performance (8x8)", True, "8"),
    "texturas_leves_minerios": ("Performance + Minerios (8x8 com contorno)", True, "8o"),
    "minerios": ("Visual (original com contorno de minerios)", False, "16"),
}

def ore_base(rel):
    n = os.path.basename(rel)
    if n.startswith("deepslate_"): return "textures/blocks/deepslate/deepslate.png"
    if n in ("nether_gold_ore.png", "quartz_ore.png"): return "textures/blocks/netherrack.png"
    if n == "gilded_blackstone.png": return "textures/blocks/blackstone.png"
    if n.startswith("ancient_debris"): return None
    return "textures/blocks/stone.png"

def expected(it, ref):
    """Imagem 8x8 esperada e metodo para um item do inventario (nao-minerio)."""
    src = Image.open(f"{ref}/{it['path']}")
    if it["group"] == "items":
        r = RD.redraw(it["path"], src, ref)
        return r if r else IR.reduce_for(it["path"], src)
    return halve(src), "bloco:caixa-2x2"

def halve(im):
    """16->8 por celula 2x2 sem zerar RGB de pixels alfa 0 (mascara de tinta do bioma em .tga):
    alfa binario (0/255): classe majoritaria (empate = 255), RGB = media dessa classe, alfa preservado como 0/255;
    alfa intermediario: media premultiplicada; opaco: media simples."""
    im = im.convert("RGBA"); w, h = im.size; assert w % 2 == 0 and h % 2 == 0, im.size
    src = im.load(); out = Image.new("RGBA", (w // 2, h // 2)); op = out.load()
    for y in range(h // 2):
        for x in range(w // 2):
            c = [src[2 * x + i, 2 * y + j] for i in (0, 1) for j in (0, 1)]
            if all(p[3] in (0, 255) for p in c):  # por celula: alfa binario -> classe majoritaria
                on = [p for p in c if p[3] == 255]; off = [p for p in c if p[3] == 0]
                g = on if len(on) >= 2 else off
                op[x, y] = tuple(round(sum(p[k] for p in g) / len(g)) for k in range(3)) + (255 if g is on else 0,)
            else:
                a = sum(p[3] for p in c)
                rgb = tuple(round(sum(p[k] * p[3] for p in c) / a) for k in range(3)) if a else (0, 0, 0)
                op[x, y] = rgb + (round(a / 4),)
    return out

def wjson(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False); f.write("\n")

def particle(src):
    """Emissor que nunca ativa e nao cria particulas (max_particles 0); identifier e render params preservados."""
    d = jsonc.load(src)["particle_effect"]["description"]
    return {"format_version": "1.10.0", "particle_effect": {
        "description": {"identifier": d["identifier"], "basic_render_parameters": d["basic_render_parameters"]},
        "components": {"minecraft:emitter_lifetime_expression": {"activation_expression": 0, "expiration_expression": 1},
                       "minecraft:emitter_rate_manual": {"max_particles": 0}}}}

def water_fog(src):
    d = jsonc.load(src)
    w = d["minecraft:fog_settings"]["distance"].get("water")
    if not w: return None
    w.update(fog_start=WATER_START, fog_end=WATER_END, render_distance_type="fixed")
    if "transition_fog" in w:  # sem rampa escura inicial: o fog ja comeca no valor final
        w["transition_fog"]["init_fog"].update(fog_start=WATER_START, fog_end=WATER_END)
        w["transition_fog"].update(min_percent=1.0, mid_percent=1.0)
    return d

def flipbook(src):
    out = []
    for e in jsonc.load(src):
        e["ticks_per_frame"] = FREEZE_TICKS
        if "frames" in e: e["frames"] = e["frames"][:1]
        if "blend_frames" in e or "frames" in e: e["blend_frames"] = False
        out.append(e)
    return out

def biomes(src):
    d = jsonc.load(src)
    for b in d["biomes"].values():
        if "water_surface_transparency" in b: b["water_surface_transparency"] = WATER_OPACITY
    return d

def save_png(im, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    im.save(path, "PNG", optimize=True)

def clear_png(src, dst):  # mesmo tamanho, 100% transparente (neutraliza particulas fixas do motor que usam o atlas)
    im = Image.open(src); save_png(Image.new("RGBA", im.size, (0, 0, 0, 0)), dst)

def icon(path):
    raw = b"".join(b"\x00" + bytes([40, 40, 40]) * 64 for _ in range(64))
    def ch(t, b): c = struct.pack(">I", len(b)) + t + b; return c + struct.pack(">I", zlib.crc32(t + b))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 9)) + ch(b"IEND", b""))

def hud_durabilidade(out):
    """HUD de durabilidade do item selecionado na hotbar (so Resource Pack, JSON UI).
    Tecnica estudada nas referencias (collection_panel sobre hotbar_items + bindings #item_durability_*);
    codigo escrito do zero. Sem teste no jogo: ver docs/DURABILIDADE_HUD.md."""
    cur, tot = "#item_durability_current_amount", "#item_durability_total_amount"
    col = lambda n: {"binding_name": n, "binding_type": "collection", "binding_collection_name": "hotbar_items"}
    wjson(f"{out}/ui/_ui_defs.json", {"ui_defs": ["ui/avalon_durabilidade.json"]})
    wjson(f"{out}/ui/hud_screen.json", {"root_panel": {"modifications": [{"array_name": "controls", "operation": "insert_front",
        "value": [{"avalon_durabilidade@avalon_dur.conteudo": {}}]}]}})
    wjson(f"{out}/ui/avalon_durabilidade.json", {"namespace": "avalon_dur",
        "item": {"type": "panel", "size": ["100%c", "100%c"], "controls": [{"linha": {"type": "stack_panel", "orientation": "horizontal", "size": ["100%c", "100%c"], "controls": [
            {"aviso": {"type": "label", "text": "\u00a7c! ", "layer": 1, "shadow": True, "bindings": [col(cur), col(tot),
                {"binding_type": "view", "source_property_name": f"(({cur} * 100) < ({tot} * 15))", "target_property_name": "#visible"}]}},
            {"texto": {"type": "label", "text": "#text", "layer": 1, "shadow": True, "bindings": [col(cur), col(tot),
                {"binding_type": "view", "source_property_name": f"('\u00a7f' + {cur} + '/' + {tot})", "target_property_name": "#text"}]}}]}}],
            "bindings": [col("#slot_selected"), col(tot),
                {"binding_type": "view", "source_property_name": f"(#slot_selected and not ({tot} = 0))", "target_property_name": "#visible"}]},
        "conteudo": {"type": "panel", "size": ["100%c", "100%c"], "anchor_from": "bottom_middle", "anchor_to": "bottom_middle", "offset": [0, -52], "controls": [
            {"hotbar": {"type": "collection_panel", "size": ["100%cm", "100%cm"], "collection_name": "hotbar_items",
                "factory": {"name": "avalon_dur_factory", "control_name": "avalon_dur.item"}, "property_bag": {"#hotbar_size": 9},
                "bindings": [{"binding_type": "view", "source_property_name": "#hotbar_size", "target_property_name": "#collection_length"}]}}]}})

def main(ref, out):
    if os.path.isdir(out): shutil.rmtree(out)
    n = 0
    for f in sorted(glob.glob(ref + "/particles/*.json")):
        wjson(f"{out}/particles/{os.path.basename(f)}", particle(f)); n += 1
    ntex = 0
    for f in sorted(glob.glob(ref + "/textures/particle/*.png")):
        clear_png(f, f"{out}/textures/particle/{os.path.basename(f)}"); ntex += 1
    wjson(f"{out}/textures/flipbook_textures.json", flipbook(ref + "/textures/flipbook_textures.json"))
    nf = 0
    for f in sorted(glob.glob(ref + "/fogs/*.json")):
        d = water_fog(f)
        if d: wjson(f"{out}/fogs/{os.path.basename(f)}", d); nf += 1
    wjson(f"{out}/biomes_client.json", biomes(ref + "/biomes_client.json"))
    hud_durabilidade(out)
    w = json.load(open(ref + "/water/water.json", encoding="utf-8")); w["minecraft:water_settings"]["caustics"]["enabled"] = False  # unica mudanca: sem caustics; resto = oficial
    wjson(f"{out}/water/water.json", w)
    inv = inv_.inventory(ref); conv = [x for x in inv if x["convert"]]
    def put(img, sp, rel):
        dst = f"{out}/subpacks/{sp}/{rel}"; os.makedirs(os.path.dirname(dst), exist_ok=True)
        img.save(dst, "TGA" if rel.endswith(".tga") else "PNG")
    for sp, (_, want8, ore_mode) in SUBPACKS.items():
        os.makedirs(f"{out}/subpacks/{sp}", exist_ok=True)
        if sp == "vanilla":  # subpack vazio de recursos: so garante uma opcao explicita com texturas originais
            open(f"{out}/subpacks/{sp}/LEIA-ME.txt", "w", newline="\n").write("Avalon Vanilla: texturas originais; so as otimizacoes basicas do pacote.\n")
        for it in inv:
            rel = it["path"]; src = Image.open(f"{ref}/{rel}")
            if it["ore"]:
                bp = ore_base(rel); r = ores.process(src, Image.open(f"{ref}/{bp}") if bp else None, halve)
                img = {None: None, "16": r["o16_b"], "8": r["o8"], "8o": r["o8_b"]}[ore_mode]
                if ore_mode == "8" and not want8: img = None
                if img is not None: put(img, sp, rel)
            elif want8 and it["convert"]: put(expected(it, ref)[0], sp, rel)
    nb = len(conv); n_ore = sum(x["ore"] for x in inv)
    wjson(f"{out}/manifest.json", {
        "format_version": 2,
        "header": {"name": "Avalon Bedrock Optimizer", "description": "Sem particulas, animacoes congeladas, agua clara. Subpacks: Vanilla, Performance (8x8), Performance + Minerios, Visual.",
                   "uuid": UUID_PACK, "version": PACK_VERSION, "min_engine_version": MIN_ENGINE},
        "modules": [{"type": "resources", "description": "Avalon Bedrock Optimizer", "uuid": UUID_MOD, "version": PACK_VERSION}],
        "subpacks": [{"folder_name": k, "name": v[0], "memory_tier": 0} for k, v in SUBPACKS.items()]})
    icon(f"{out}/pack_icon.png")
    print(f"particles={n} particle_textures={ntex} water_fogs={nf} convertidos_8x8={nb} minerios={n_ore}")

if __name__ == "__main__": main(sys.argv[1], sys.argv[2])
