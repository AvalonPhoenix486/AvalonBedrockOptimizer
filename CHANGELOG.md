# Changelog

## 0.7.0 (2026-12-28) - licoes das 5 referencias
- HUD de durabilidade (durabilidade atual do item selecionado, `atual/total`, aviso `!` abaixo de 15%) por JSON UI, so Resource Pack; codigo original (`pack/ui/`).
- Agua: `water/water.json` derivado do oficial com caustics desligado.
- Validador: confere ui_defs/hud_screen/factory/colecao e agua == oficial exceto caustics; 5 novos testes negativos (38 no total).
- Docs: `REFERENCIAS_ANALISE.md`, `REFERENCIAS_INVENTARIO.json`; viabilidade de info contextual corrigida.
- Preservados: 4 subpacks, Ore Border, 194 particulas, 83 animacoes, sem fog, grama, itens, cristal. NAO testado em jogo.

## 0.6.0 (2026-12-28) - itens em 8x8
- 929 texturas de item (ferramentas de todos os materiais, armas, armaduras (icone), alimentos, pocoes, ovos, discos, mapas, etc.) em 8x8 nos subpacks Performance; total 2270 recursos 8x8.
- Reducao de itens com contorno/contraste; redesenho 8x8 de correntes, frascos de pocao e flechas com pocao; modo de detalhe para cacos de ceramica, moldes e mapas.
- Inventario completo por recurso (CSV/JSON), validador de itens e 10 novos testes negativos (item esquecido, associacao trocada, armadura vestida/mob alterados, redesenho adulterado, atlas quebrado, bloco/item novo sem conversao).
- Preservados: 4 subpacks, Ore Border, 194 particulas, 83 animacoes, agua, sem fog, grama, itens originais no Vanilla/Visual, cristal.

## 0.5.0 (2026-12-26) - cobertura 8x8 total e Ore Border correto
- 8x8 para todos os recursos oficiais compativeis: 1341 de 1346 (blocos funcionais, baus e shulkers incluidos); 5 excecoes documentadas. Descoberta automatica, sem lista manual.
- Ore Borders: contorno no perimetro da face (antes: fragmentos). 21 minerios (inclui ancient debris e gilded blackstone), 16x16 e 8x8 proprio.
- Validador de cobertura (inventario, faces, animacoes, alfa, grama, minerios) + 11 novos testes negativos (inclui bloco novo nao convertido).
- Preservados: subpacks (nomes e funcoes), 194 particulas, 83 animacoes, agua, sem fog, grama, ferramentas originais, cristal.

## 0.4.0 (2026-12-26) - correcoes da v0.3.0
- Recuperado o 8x8 efetivo (84 texturas de bloco; conjunto da v0.2.0 + tabuas + ardosia), com a correcao da grama preservada.
- Removidas as 35 ferramentas Avalon; ferramentas voltam as originais.
- Minerios (18): contorno discreto de 1 px, 16x16 e 8x8 adaptado, na propria textura.
- Subpacks reorganizados num contrato estavel: Vanilla, Performance, Performance + Minerios, Visual (docs/SUBPACKS.md).
- Validador reescrito (8x8 efetivo, alfa/mascara, grama, minerios, contrato) + testes negativos (tests/test_negative.py).
- Viabilidade das informacoes contextuais documentada (docs/VIABILIDADE_INFO_CONTEXTUAL.md); nada implementado.
- Preservados: 194 particulas neutralizadas, texturas de particula transparentes, 83 animacoes congeladas, agua clara, sem fog, cristal oficial intacto.

## 0.3.0 (2026-12-25)
- Grama: lateral corrigida (alfa = mascara de tinta). Texturas por simplificacao de paleta 16x16 (revogado na 0.4.0). Ferramentas Avalon (removidas na 0.4.0).

## 0.2.0 (2026-12-24)
- Todas as particulas neutralizadas, agua clara, sem fog, subpack de texturas 8x8 e de ferramentas menores.

## 0.1.0 (2026-12-24)
- Primeira versao: particulas, animacoes congeladas, subpacks de fog.
