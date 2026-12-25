# Engenharia reversa dos packs de referencia

Ferramenta: `tools/analyze_ref.py` (somente leitura; nada foi copiado para o Avalon). Comparado com `Mojang/bedrock-samples` 8f675ac. Packs: ZN Pack V7 (3419 arquivos, `manifest` format 3, min engine 1.26.0) e FPS Optimizer 2.10.0 (826 arquivos, format 3, min engine 1.26.40). Credito/licenca: o ZN Pack V7 lista no `creditos.txt` varios packs de terceiros e inclui UI GPL3; nenhum arquivo foi reutilizado. Licenca do FPS Optimizer nao identificada: nada reutilizado.

| Tema | ZN Pack V7 | FPS Optimizer 2.10.0 | Aplicado no Avalon |
|---|---|---|---|
| Diretorios | `textures` 2412, `sounds` 307, `subpacks` 258, `particles` 122, UI/betmc, `fogs`, `attachables`, `models`, shaders | `subpacks` 409 (max_fps 344), `textures` 268, `fogs` 98, so 14 particulas na raiz | tudo gerado por script a partir dos oficiais; so `particles`, `textures`, `fogs`, `biomes_client.json`, `subpacks` |
| Tamanho dos PNG | predominante 16x16 (1250); so 6 blocos oficiais mudam de tamanho (fases de plantacoes: 16x16 -> 16x128, flipbook) | muitos 1x1 / 2x2 / 3x3 (substitutos transparentes de particulas e UI) | **simplificar sem reduzir**: 16x16 mantido; texturas de particula transparentes no tamanho original |
| Canal alfa | RGBA 1968, P 157, RGB 290 | RGBA/LA/P | alfa preservado pixel a pixel (validador compara com o oficial); em TGA o alfa e mascara de tinta |
| Simplificacao de blocos | apenas 74 de 963 blocos com menos cores que o vanilla (sobretudo animados); a maioria so recolorida | nao mexe em blocos comuns (so fogo/portal/sculk em subpack) | paleta reduzida por grupo (mediancut + faixa de luminancia do original), so em 53 texturas de terreno/vegetacao |
| Atlas | `terrain_texture.json` com 21 entradas (substituicoes pontuais) | usa `flipbook_textures.json` por subpack | nao toca no atlas; substitui arquivos pelo mesmo caminho/extensao |
| Ferramentas | icones 16x16 redesenhados; "pequenas" = pegada ~10x10 (bbox 4..14 / 3..13) dentro do quadro 16x16, em `subpacks/subpack_3,4,7,8/textures/items` (37 arquivos cada) | nao trata | sprites desenhados a mao, pegada 12x12 centrada (corpo 10x10 + contorno), 35 icones, material + cabo vinho + pomo roxo |
| Particulas | 116 de 122 com `max_particles 0` (nome mantido) | `max_fps`: 177 arquivos; `default`: 48; `block_destruct` com `max_particles 0`; texturas de particula 1x1 transparentes | todas as 194 com `max_particles 0`; texturas de particula transparentes (v0.2.0, mantido) |
| Flipbook | so 6 entradas, nenhuma congelada | arquivo por subpack, sem congelamento extremo | 83 entradas congeladas (testado no aparelho na v0.1.0/0.2.0) |
| Subpacks | 8 (combinacoes 4x2: ferramentas, coracao, UI), `memory_performance_tier` 0 | 2 (max_fps/default) + `settings` com 32 itens | 3 por combinacao (um subpack por vez no Bedrock); chave `memory_tier` 0 (funciona no aparelho) |
| Manifest | format 3, `capabilities: ["pbr"]`, 6 settings | format 3, 32 settings (sliders `opt:*`) | format 2, sem settings (nao verificado o motor dos settings) |
| Agua | `water/water.json` (Vibrant Visuals) + fog de agua 1032..1064 | idem | fog de agua 32..128 + opacidade em `biomes_client.json` |

## Conclusoes tecnicas
1. Nenhum dos dois reduz blocos comuns para 8x8: o ganho de "textura leve" nao vem de resolucao. Por isso a v0.3.0 abandonou o 8x8 da v0.2.0 (D-040).
2. Em `grass_side.tga` o alfa e **mascara de tinta de bioma**: pixels de terra tem alfa 0 e cor real. Qualquer redimensionamento com alfa pre-multiplicado zera a cor da terra (causa do escurecimento da v0.2.0, confirmada: terra virou (0,0,0,0)).
3. A tecnica de particulas (`max_particles 0` + textura transparente) e a mesma usada pelos dois packs.
4. "Ferramentas pequenas" nos packs sao icones redesenhados, nao reduzidos.
Limitacao: so os anexos foram examinados; versoes mais novas dos criadores em outras plataformas nao foram consultadas.
