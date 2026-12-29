# Analise tecnica das 5 referencias (2026-12-28)

Escopo: estudo de tecnica, sem copiar arquivos. Evidencia = arquivos dos proprios packs. Nada aqui foi testado no Minecraft ou no aparelho.
Inventario agregado: `docs/REFERENCIAS_INVENTARIO.json` (gerado por `tools/ref_inventory.py`; 10734 arquivos, 5 packs; confere com o CSV fornecido).

## 1. Cobertura da analise (o que foi realmente examinado)

| Pack | Arquivos | Examinado a fundo | Examinado so por estrutura/amostra | Nao examinado |
|---|---|---|---|---|
| Item Info+ v1.17 | 79 | manifest, README/termos, `texts/en_US.lang` (mecanismo), `font/glyph_F1.png` (dimensao), `ui/*.json`, subpacks | outros 58 `.lang` (mesmo mecanismo por construcao) | exatidao dos valores por item |
| FPS Optimizer 2.10.0 | 826 | manifest (format 3, `settings`), `ui/durability_display/*`, `ui/hud_screen.json`, `water/water.json`, `shadows`, particulas (formula), render_controllers (amostra), fogs max_fps (amostra) | 340 PNG, 98 fogs, subpacks | sons, attachables/animations ender |
| Araya 3.0.0 | 341 | manifest, fogs (amostra), materials, render_controllers, `entity/player` (cabecalho) | 243 arquivos de subpack | conteudo de `models/entity`, `ui/*` |
| ultramarine_nightfall | 6069 | manifest, estrutura, materials, `.brarchive` (cabecalho), splashes, fontes (lista) | 5611 PNG/288 TGA (PBR/texturas) | conteudo dos `.brarchive`, `.fsb`, `.hdr`, sons, texts |
| ZN Pack V7 | 3419 | creditos/licenca, estrutura, `ui/durability_display`, `ui/immersive` (lista), shaders (selection_box), `water/water.json`, particulas (analise anterior em ENGENHARIA_REVERSA.md) | 2365 PNG, 306 OGG | sons, uibt, betmc_* |

Pendente (lotes futuros): decodificar `.brarchive` (formato: magic + indice com nomes de arquivo; nomes parecem ofuscados), `.fsb`, `.hdr`; ler materiais/HLSL de Ultramarine; sons.

## 2. Formatos encontrados
- `.material`/`.hlsl`: variantes de materiais/shaders do motor (`+defines`, `+states`). Em ZN `selection_box.fragment` forca cor 100.0 (contorno branco de selecao). Exige shaders por plataforma; **DESCARTADO** (risco de incompatibilidade no Android, material pack so e aceito em condicoes especificas, nao verificavel aqui).
- `.brarchive`: contem entity/animations/attachables comprimidos; conteudo ofuscado, nao analisado; impossivel auditar licenca/conteudo: **descartado**.
- `.lang`: nomes de item com glyphs (Item Info+). `.mcmeta` (ZN): residuo de pack Java, sem funcao em Bedrock (nao confirmado em jogo).

## 3. Comparacao por categoria

| Categoria | Melhor implementacao | Evidencia | Decisao Avalon |
|---|---|---|---|
| Particulas | FPS Optimizer: formula com `query.get_pack_setting` (volume, limite, toggles) | `particles/*.json` | Avalon: neutralizacao total (max_particles 0) e mais forte p/ desempenho; ajustes por usuario so via pack settings (ver 6). |
| Fog | Avalon (sem fog); Araya/ZN: fog 1032..1064 (efeito nulo) | fogs/ | Mantido: sem fog. FPS Optimizer max_fps: ar 52..80 (reduz visao, nao distancia real). |
| Agua | FPS Optimizer: `water/water.json` caustics off, ondas off | `water/water.json` | **Reimplementado** (derivado do oficial, so caustics=false). ZN ativa ondas (caro). |
| Sombras | FPS Optimizer `shadows/global.json` blocky_shadows | arquivo | Pendente: sem arquivo oficial local para validar; nao implementado. |
| Durabilidade HUD | FPS Optimizer/ZN (mesma base "Durability Viewer") | `ui/durability_display/hud.json` | **Reimplementado** (codigo original, minimo). |
| Info estatica de item | Item Info+ (lang+glyph) | `texts/en_US.lang` | **Descartado como copia**; ver 5. |
| Render controllers | Araya: `part_visibility: query.is_on_screen` (nao desenha fora da tela) | `render_controllers/` | Candidato, so para entidades que o pack ja sobrescreve (nenhuma hoje); pendente. |
| Fontes/UI imersiva | ZN (GPL3 base BetMC), Ultramarine | uibt, betmc_* | Descartado: peso de UI, licenca GPL (misturaria licencas), contra "desempenho acima de estetica". |
| Texturas | Ultramarine/ZN: PBR/16x+ | | Fora do objetivo (Avalon e 8x8). |
| Subpacks | FPS Optimizer: 2 subpacks + `settings` (11 controles) | manifest.json | Pendente: pack settings (ver 6). |
| Sons | ZN (306 OGG) | | Descartado (fora do escopo; aumenta tamanho). |

## 4. Durabilidade no HUD (implementado)
Tecnica: `collection_panel` sobre `hotbar_items`, com factory; bindings de colecao `#slot_selected`, `#item_durability_current_amount`, `#item_durability_total_amount`; `#visible` por expressao. Prova nos arquivos de FPS Optimizer e ZN: **a durabilidade ATUAL e legivel por JSON UI, sem Behavior Pack.** Isto corrige `docs/VIABILIDADE_INFO_CONTEXTUAL.md` (versao anterior dizia "nada so com RP").
Avalon: `ui/_ui_defs.json`, `ui/hud_screen.json`, `ui/avalon_durabilidade.json` (texto `atual/total` acima da hotbar, `!` vermelho abaixo de 15%). Gerado por `tools/gen_pack.py::hud_durabilidade`. Custo: 9 itens de colecao com bindings que so avaliam com item selecionado e durabilidade != 0.
Riscos (nao verificados em jogo): (a) significado exato de `current` (restante) segue as referencias, nao testado; (b) `_ui_defs.json` de dois packs ativos podem conflitar; (c) mudanca de JSON UI entre versoes do jogo; (d) offset [0,-52] pode sobrepor a barra de vida/fome em telas pequenas. Alternativa a ajustar apos teste do usuario.

## 5. Item Info+ (mecanismo e viabilidade)
- Mecanismo: o nome do item em `texts/<lang>.lang` recebe glyphs (`\uf110` etc.) da fonte `font/glyph_F1.png` mais **valores digitados a mao** (ex.: `Golden Apple \uf1102 \uf1114.8 \uf10a1.6s`; tocha: luz 14; carvao: combustivel 8). Painel de opcoes em `ui/how_to_play_screen.json` + `foodicon_section.json`. Subpacks mudam so o estilo dos icones.
- Logo: fome, saturacao, luz, combustivel, durabilidade **maxima**, dano, compostagem sao **dados estaticos** em RP. Nao e leitura em tempo real e nao depende de BP.
- Durabilidade atual: possivel por JSON UI (secao 4). Fome/saturacao, luz, combustivel: RP exige tabela estatica; BP/Script API tem `ItemFoodComponent` e `ItemDurabilityComponent` (ressalva "data-driven" nao confirmada), sem API encontrada para luz/combustivel.
- Licenca: "All rights reserved"; edicao so para uso pessoal; sem redistribuicao. **Nao incorporado.** Reimplementar exigiria tabela propria verificada contra a versao 1.26.71.1 (dados de comida/luz/combustivel nao existem no resource_pack oficial local); sem fonte verificavel, **nao implementado** (nada inventado). Tambem toca em `.lang` (nomes de todos os itens), com impacto de manutencao alto.

## 6. Pack settings (FPS Optimizer)
Manifest format 3 + `settings` (slider/toggle) + `query.get_pack_setting('opt:...')` em particulas/render controllers. Permitiria opcoes sem multiplicar subpacks. Nao implementado: exige mudar manifest (format 3, min_engine 1.26.40), recursos de comportamento nao testaveis aqui e arriscaria o contrato dos 4 subpacks. **Candidato v0.8.0**, depois de teste do usuario na v0.7.0.

## 7. Matriz

| Solucao | Origem | Classe | Justificativa |
|---|---|---|---|
| Durabilidade atual no HUD | FPS Opt./ZN | **Reimplementada (mesma tecnica)** | Codigo proprio; licenca da origem nao permite copia sem verificacao |
| Agua sem caustics | FPS Opt. | **Adaptada/melhorada** | Gerada do oficial; so 1 campo muda; validada contra o oficial |
| Pack settings | FPS Opt. | Adiada | Ver 6 |
| `is_on_screen` em render controllers | Araya | Adiada | Avalon nao sobrescreve entidades |
| Sombras blocky | FPS Opt. | Adiada | Falta valor oficial para comparar |
| Info estatica de item (lang+glyph) | Item Info+ | Descartada | Licenca restritiva, dados nao verificaveis |
| Luz/combustivel/fome | Item Info+ | Inviavel verificavel | Ver 5 |
| UI imersiva, fontes, menu | ZN | Descartada | GPL, peso, estetica |
| Shaders/HLSL, materiais | ZN/Ultramarine | Descartada | Risco de compatibilidade Android |
| `.brarchive`/PBR | Ultramarine | Descartada | Ofuscado, fora do objetivo |
| Fog de bioma | Araya/ZN/FPS | Descartada | Avalon sem fog por decisao |
| Sons | ZN | Descartada | Fora do escopo |

## 8. Validacoes
- Estatica: `tools/validate_pack.py` (agora confere ui_defs/hud_screen/factory/colecao e agua == oficial exceto caustics).
- Automatizada: `tests/test_negative.py` 38/38 (5 novas mutacoes: ui_defs quebrado, controle inexistente, colecao errada, caustics ligado, agua alterada).
- Build reprodutivel; CI Windows PS 5.1 a rodar. **Nenhum teste no Minecraft/aparelho; FPS nao medido.**

## 9. Limitacoes e pendencias
- Verificar em jogo: HUD (posicao, significado de `current`), subpack selection, agua.
- Pack settings, sombras, render controllers: pendentes.
- Ultramarine `.brarchive/.fsb/.hdr/sons`, ZN `uibt/betmc_*` e sons: nao analisados em profundidade.
- 1.26.71.1 sem tag oficial: referencia 1.26.70.3.
