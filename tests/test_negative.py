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
    d = p + SP + "texturas_leves/textures/items"; os.makedirs(d); Image.new("RGBA", (16, 16), (200, 0, 80, 255)).save(d + "/iron_pickaxe.png")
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
MUT = [mut_grass_zero, mut_grass_alpha, mut_16, mut_missing, mut_tool, mut_ore_plain, mut_ore_ref8, mut_rename, mut_particle, mut_flip, mut_particle_tex, mut_crystal, mut_vanilla]
def run(p):
    mc = p + "x.mcpack"
    with zipfile.ZipFile(mc, "w") as z:
        for r, _, fs in os.walk(p + "pack"):
            for f in fs: z.write(os.path.join(r, f), os.path.relpath(os.path.join(r, f), p + "pack").replace(os.sep, "/"))
    return subprocess.run([sys.executable, "-W", "ignore", ROOT + "/tools/validate_pack.py", p + "pack", mc, REF], capture_output=True, text=True)
bad = 0
for m in [None] + MUT:
    t = tempfile.mkdtemp() + "/"; shutil.copytree(ROOT + "/pack", t + "pack"); shutil.copytree(ROOT + "/assets", t + "assets")
    if m: m(t)
    r = run(t); passed = r.returncode == 0; want = m is None
    print(("OK  " if passed == want else "FALHA"), "controle (sem mutacao) aprovado" if m is None else f"{m.__name__} reprovado" if not passed else f"{m.__name__} NAO detectado")
    bad += passed != want; shutil.rmtree(t)
sys.exit(1 if bad else 0)
