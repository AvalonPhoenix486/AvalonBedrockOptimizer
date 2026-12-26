# Otimizacoes do pack (v0.2.0)

Fonte dos originais: Mojang/bedrock-samples `8f675ac1018d3c170a8cc1027421275c7867ad2b` (`resource_pack`). Gerador: `tools/gen_pack.py`. **Nenhum ganho de FPS foi medido.** Beneficios abaixo sao ESPERADOS. Resultados do teste real da v0.1.0 (usuario, OPPO A6x): tochas, fogueiras, lava, fogo, agua, vagalume, portal, magma e algas sem animacao = funcionou.

## Base (sempre ativa)
### 1. Particulas (194 arquivos oficiais, `particles/*.json`)
- Alteracao: cada arquivo mantem `identifier` e `basic_render_parameters`; emissor com `activation_expression 0` e `max_particles 0` (nunca emite).
- Causa do erro da v0.1.0: `block_destruct`, `block_slide`, `breaking_item_*` e `bubble_column_*` estavam numa lista de excecoes (erro meu). Agora TODOS sao neutralizados, inclusive a quebra de blocos (`block_destruct`, textura `atlas.terrain`). O FPS Optimizer usa o mesmo mecanismo (`max_particles 0`), verificado no pack de referencia.
- Efeito colateral: sem feedback visual de quebra, explosoes, critico, cura, portais, bolhas etc.
### 2. Texturas de particula (`textures/particle/*.png`, 32 arquivos)
- Alteracao: mesmo tamanho, 100% transparentes.
- Motivo: particulas que o motor cria sem arquivo JSON (nao ha arquivo oficial de "fuligem/cinza" do Nether) usam essas texturas; tornar o atlas transparente as esconde mesmo que sejam criadas. **Hipotese nao verificada** para a fuligem: depende de ela usar `particles.png`. Ela continua sendo simulada pelo motor (so fica invisivel).
- Limite: o Resource Pack nao impede o motor de criar particulas internas; so as torna invisiveis/vazias.
### 3. Animacoes (`textures/flipbook_textures.json`, 83 entradas)
- Igual a v0.1.0 (confirmado no aparelho): `ticks_per_frame 1000000`, 1 quadro, sem blend. Cobre fogo, fogueira, lanternas, agua, lava, magma, portal, algas, grama marinha, vagalume, sculk, command blocks etc.
### 4. Agua mais clara
- Mecanismos reais: (a) `fogs/*.json` secao `water`: o escurecimento vem do fog submerso (vanilla fim=60 blocos + rampa escura de 30 s); agora inicio 32, fim 128 e sem rampa; (b) `biomes_client.json`: `water_surface_transparency` 0.65 -> 0.4 (superficie, vista de fora; semantica aparentemente opacidade, nao confirmada em jogo). (c) `water/water.json` so vale em Vibrant Visuals: nao alterado.
- 80 arquivos de fog sao regravados; ceu (`air`) e clima (`weather`) ficam exatamente como no jogo (nao ha mais fog artificial).
- Ajuste fino: constantes `WATER_START/WATER_END/WATER_OPACITY` em `tools/gen_pack.py`.
- Valores finais dependem do seu gosto: diga "mais claro" ou "menos claro".

## Subpacks (contrato estavel: ver docs/SUBPACKS.md)
| Opcao no jogo | Pasta | Conteudo (alem da base: particulas, animacoes, agua) |
|---|---|---|
| Vanilla | `vanilla` | texturas originais |
| Performance (8x8) | `texturas_leves` | 84 texturas de bloco com **resolucao efetiva 8x8** (conjunto da v0.2.0 + tabuas + ardosia) e os 18 minerios em 8x8 sem contorno |
| Performance + Minerios | `texturas_leves_minerios` | o mesmo conjunto 8x8, com os 18 minerios 8x8 **com contorno de 1 px** (desenho 8x8 proprio, nao reducao do 16x16 contornado) |
| Visual | `minerios` | texturas originais + 18 minerios 16x16 com contorno de 1 px |
- 8x8: caixa 2x2 por celula. Texturas com alfa 0/255 (mascara de tinta de bioma em `.tga`, transparencia em plantas): alfa = classe majoritaria da celula (empate = 255) e RGB = media dessa classe, **nunca zerado** (causa da grama escura da v0.2.0). Regra no validador.
- Minerios: pixels que nao pertencem a textura-base (stone / deepslate / netherrack) formam a mascara; contorno = 1 px nos vizinhos 4-conectados da mascara, so sobre pixels de fundo, cor = media da base x 0,42 (16x16) ou x 0,70 (8x8, revisado visualmente para nao pesar). Sem overlay, particula, brilho ou luz. `ancient_debris` e `gilded_blackstone` nao sao `*_ore`: fora.
- Ferramentas: **originais** (nenhum override de `textures/items`). As 35 ferramentas Avalon foram removidas definitivamente (D-043).
- Efeito de desempenho: **nao medido**. Visual verificado em previa (docs/evidencias/); **nao** testado no Minecraft.

## Removido
- Subpacks de fog 2/3/4 chunks (sem beneficio observado e pior visual).

## Referencias analisadas (nada copiado)
- **ZN Pack V7** (anexo): compilacao de packs de terceiros (`creditos.txt` lista Durability Viewer, No-particles-MAX-FPS, No FOG Ultra etc.). Contem UI GPL3 de terceiros e muitos assets sem licenca clara: **nenhum arquivo ou codigo incorporado**. Aprendido: "ferramentas pequenas" = so PNGs de icone em `subpacks/subpack_N/textures/items`; subpacks por combinacao (8) — nos mantemos 3.
- **FPS Optimizer 2.10.0** (anexo): `max_fps` = particulas com `max_particles 0`, texturas de particula 1x1 transparentes e fog de agua 1032..1064; `default` = 48 particulas; `settings` com sliders (recurso de manifest `format_version 3`, `min_engine_version 1.26.40`). Aprendido o mecanismo; implementacao propria. Sliders nao adotados (exigem formato 3 e verificacao do motor).
- Versoes mais novas dos criadores em outras plataformas: nao consultadas (so os anexos foram examinados).
