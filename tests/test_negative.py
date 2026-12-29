"""Testes negativos: cada mutacao do pack deve ser REPROVADA por tools/validate_pack.py. Uso: test_negative.py <ref resource_pack>"""
import sys, os, shutil, subprocess, tempfile, zipfile, json
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); REF = sys.argv[1]
SP = "pack/subpacks/"
def mut_grass_zero(p):  # regressao v0.2.0: RGB da terra zerado
    f = p + SP + "texturas_leves/textures/blocks/grass_side.tga"; im = Image.open(f).convert("RGBA")
    im.putdata([(0, 0, 0, 0) if q[3] == 0 else q for q in im.getdata()]); im.save(f, "TGA")
def mut_grass_alpha(p):  # mascara de tinta invertida
    f = p + SP + "texturas_leves/textures/blocks/grass_side.tga"; im = Image.open(f).convert("RGBA")
    im.putdata([q[:3] + (255 - q[3],) for q in im.getdata()]); im.save(f, "TGA")
def mut_16(p):  # 16x16 em vez de 8x8 (regressao v0.3.0)
    f = p + SP + "texturas_leves/textures/blocks/stone.png"; Image.open(f).resize((16, 16), Image.NEAREST).save(f)
def mut_missing(p): os.remove(p + SP + "texturas_leves/textures/blocks/cobblestone.png")
def mut_tool(p):
    d = p + SP + "minerios/textures/items"; os.makedirs(d, exist_ok=True); Image.new("RGBA", (16, 16), (200, 0, 80, 255)).save(d + "/iron_pickaxe.png")  # ferramenta alterada no Visual
def mut_ore_plain(p):  # minerio Visual sem contorno
    f = p + SP + "minerios/textures/blocks/iron_ore.png"; shutil.copy(REF + "/textures/blocks/iron_ore.png", f)
def mut_ore_ref8(p):  # 8x8+contorno trocado por 8x8 sem contorno
    shutil.copy(p + SP + "texturas_leves/textures/blocks/gold_ore.png", p + SP + "texturas_leves_minerios/textures/blocks/gold_ore.png")
def mut_rename(p): os.rename(p + SP + "minerios", p + SP + "visual")
def mut_particle(p):
    f = p + "pack/particles/arrowspell.json"; d = json.load(open(f)); d["particle_effect"]["components"]["minecraft:emitter_rate_manual"]["max_particles"] = 5; json.dump(d, open(f, "w"))
def mut_flip(p):
    f = p + "pack/textures/flipbook_textures.json"; d = json.load(open(f)); d[0]["ticks_per_frame"] = 5; json.dump(d, open(f, "w"))
def mut_particle_tex(p):
    f = [x for x in os.listdir(p + "pack/textures/particle")][0]; Image.new("RGBA", (4, 4), (255, 255, 255, 255)).save(p + "pack/textures/particle/" + f)
def mut_crystal(p): open(p + "assets/official/avalon_crystal.png", "ab").write(b"x")
def mut_vanilla(p): shutil.copy(REF + "/textures/blocks/stone.png", p + SP + "vanilla/stone.png")
BL = "textures/blocks/"
def mut_forgot_texture(p): shutil.copy(REF + "/" + BL + "stone_granite.png", p + SP + "texturas_leves/" + BL + "stone_granite.png")  # 16x16 esquecida
def mut_forgot_side(p): shutil.copy(REF + "/" + BL + "furnace_side.png", p + SP + "texturas_leves/" + BL + "furnace_side.png")  # lateral da fornalha esquecida
def mut_functional_missing(p): os.remove(p + SP + "texturas_leves_minerios/" + BL + "blast_furnace_front_off.png")  # bloco funcional nao convertido
def mut_ore_variant_plain(p): shutil.copy(REF + "/" + BL + "deepslate/deepslate_gold_ore.png", p + SP + "minerios/" + BL + "deepslate/deepslate_gold_ore.png")
def mut_ore_fragment_outline(p):  # contorno nos fragmentos em vez do perimetro
    f = p + SP + "minerios/" + BL + "diamond_ore.png"; im = Image.open(f).convert("RGBA")
    for xy in ((5, 5), (6, 5), (7, 6), (9, 9)): im.putpixel(xy, (10, 10, 10, 255))
    im.save(f)
def mut_alpha(p):
    f = p + SP + "texturas_leves/" + BL + "glass.png"; im = Image.open(f).convert("RGBA"); px = im.load(); px[3, 3] = px[3, 3][:3] + (7,); im.save(f)
def mut_alpha_leaves(p):
    f = p + SP + "texturas_leves/" + BL + "leaves_oak.tga"; im = Image.open(f).convert("RGBA"); px = im.load(); px[2, 2] = px[2, 2][:3] + (255 - px[2, 2][3],); im.save(f, "TGA")
def mut_animated(p):  # tira animada com altura quebrada
    f = p + SP + "texturas_leves/" + BL + "fire_0.png"; im = Image.open(f); im.crop((0, 0, im.width, im.height - 3)).save(f)
def mut_ore_border_inner(p):  # contorno do 8x8 com pixel interior alterado
    f = p + SP + "texturas_leves_minerios/" + BL + "iron_ore.png"; im = Image.open(f).convert("RGBA"); im.putpixel((3, 3), (0, 0, 0, 255)); im.save(f)
IT = "textures/items/"
def mut_item_forgot(p): shutil.copy(REF + "/" + IT + "diamond_sword.png", p + SP + "texturas_leves/" + IT + "diamond_sword.png")  # espada em 16x16
def mut_item_swapped(p): shutil.copy(p + SP + "texturas_leves/" + IT + "iron_sword.png", p + SP + "texturas_leves/" + IT + "diamond_sword.png")  # associacao incorreta
def mut_armor_worn(p):  # armadura vestida (entidade) NAO pode ser alterada
    d = p + SP + "texturas_leves/textures/models/armor"; os.makedirs(d); Image.new("RGBA", (32, 16), (9, 9, 9, 255)).save(d + "/iron_1.png")
def mut_mob(p):
    d = p + SP + "texturas_leves/textures/entity/zombie"; os.makedirs(d); Image.new("RGBA", (32, 16), (9, 9, 9, 255)).save(d + "/zombie.png")
def mut_redraw(p):
    f = p + SP + "texturas_leves/" + IT + "chain.png"; im = Image.open(f).convert("RGBA"); im.putpixel((3, 0), (255, 0, 255, 255)); im.save(f)
def mut_item_alpha(p):
    f = p + SP + "texturas_leves/" + IT + "bow_standby.png"; im = Image.open(f).convert("RGBA"); px = im.load(); px[0, 0] = (50, 50, 50, 255); im.save(f)
def mut_atlas(p):
    f = p + SP + "texturas_leves/" + IT + "compass_atlas.png"; im = Image.open(f); im.crop((0, 0, im.width, im.height - 3)).save(f)
def mut_item_in_visual(p): shutil.copy(REF + "/" + IT + "apple.png", p + SP + "minerios/" + IT + "apple.png") if os.makedirs(p + SP + "minerios/" + IT, exist_ok=True) is None else None
def mut_item_in_vanilla(p): shutil.copy(REF + "/" + IT + "apple.png", p + SP + "vanilla/apple.png")
def mut_ui_defs(p): open(p + "pack/ui/_ui_defs.json", "w").write('{"ui_defs": ["ui/inexistente.json"]}')  # ui_defs quebrado
def mut_hud_ref(p):  # hud_screen apontando para controle que nao existe
    f = p + "pack/ui/hud_screen.json"; open(f, "w").write(open(f).read().replace("avalon_dur.conteudo", "avalon_dur.fantasma"))
def mut_hud_collection(p):  # HUD lendo colecao errada
    f = p + "pack/ui/avalon_durabilidade.json"; open(f, "w").write(open(f).read().replace('"collection_name": "hotbar_items"', '"collection_name": "armor_items"'))
def mut_caustics(p):  # agua com caustics ligado (igual ao oficial) nao pode passar
    f = p + "pack/water/water.json"; open(f, "w").write(open(f).read().replace('"enabled": false', '"enabled": true', 1))
def mut_water_val(p):  # valor alterado fora do contrato
    f = p + "pack/water/water.json"; open(f, "w").write(open(f).read().replace('"octaves": 28', '"octaves": 3'))
MUT = [mut_caustics, mut_water_val, mut_ui_defs, mut_hud_ref, mut_hud_collection, mut_item_forgot, mut_item_swapped, mut_armor_worn, mut_mob, mut_redraw, mut_item_alpha, mut_atlas, mut_item_in_visual, mut_item_in_vanilla, mut_forgot_texture, mut_forgot_side, mut_functional_missing, mut_ore_variant_plain, mut_ore_fragment_outline, mut_alpha, mut_alpha_leaves, mut_animated, mut_ore_border_inner, mut_grass_zero, mut_grass_alpha, mut_16, mut_missing, mut_tool, mut_ore_plain, mut_ore_ref8, mut_rename, mut_particle, mut_flip, mut_particle_tex, mut_crystal, mut_vanilla]
def run(p, ref=None):
    mc = p + "x.mcpack"
    with zipfile.ZipFile(mc, "w") as z:
        for r, _, fs in os.walk(p + "pack"):
            for f in fs: z.write(os.path.join(r, f), os.path.relpath(os.path.join(r, f), p + "pack").replace(os.sep, "/"))
    return subprocess.run([sys.executable, "-W", "ignore", ROOT + "/tools/validate_pack.py", p + "pack", mc, ref or REF], capture_output=True, text=True)
bad = 0
for m in [None] + MUT:
    t = tempfile.mkdtemp() + "/"; shutil.copytree(ROOT + "/pack", t + "pack"); shutil.copytree(ROOT + "/assets", t + "assets")
    if m: m(t)
    r = run(t); passed = r.returncode == 0; want = m is None
    print(("OK  " if passed == want else "FALHA"), "controle (sem mutacao) aprovado" if m is None else f"{m.__name__} reprovado" if not passed else f"{m.__name__} NAO detectado")
    bad += passed != want; shutil.rmtree(t)
# bloco novo no oficial (futura versao) sem conversao no pack: precisa ser detectado
t = tempfile.mkdtemp() + "/"; shutil.copytree(ROOT + "/pack", t + "pack"); shutil.copytree(ROOT + "/assets", t + "assets")
shutil.copytree(REF, t + "ref"); shutil.copy(REF + "/textures/blocks/stone.png", t + "ref/textures/blocks/bloco_novo_1_99.png"); shutil.copy(REF + "/textures/items/apple.png", t + "ref/textures/items/item_novo_1_99.png")
r = run(t, t + "ref"); passed = r.returncode == 0
print("OK  " if not passed else "FALHA", "bloco_novo_nao_convertido reprovado" if not passed else "bloco novo NAO detectado"); bad += passed; shutil.rmtree(t)
sys.exit(1 if bad else 0)
