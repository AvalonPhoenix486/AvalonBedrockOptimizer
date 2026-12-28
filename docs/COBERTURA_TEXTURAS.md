# Cobertura 8x8 do subpack Performance (v0.6.0)

Inventario automatico (`tools/inventory.py`, `tools/inventory_full.py`) do resource_pack oficial (bedrock-samples `v1.26.70.3`, ver COMPATIBILIDADE). Lista individual de cada recurso (id, caminho, categoria, familia/variantes, 8x8, metodo, validacao): **docs/INVENTARIO_COMPLETO.csv** (e .json). O validador recalcula tudo a cada execucao.

| Item | Valor |
|---|---|
| Recursos de textura de cor (blocos, itens, baus/shulkers) | **2275** (1317 blocos + 929 itens + 29 blocos-entidade) |
| Compativeis com a reducao | **2270** |
| Convertidos no Performance e no Performance + Minerios | **2270 (100%)** |
| Em 16x16 por excecao | 5 (todas de bloco, abaixo) |
| Validacao individual | 2270 OK / 0 FALHA (CSV) |

## Metodos de conversao (coluna `metodo`)
- `bloco:caixa-2x2`: celula 2x2; alfa 0/255 -> classe majoritaria (empate 255), RGB = media da classe (nunca zerado; grama/tinta); alfa intermediario -> media pre-multiplicada.
- `item:reducao-com-contorno`: mesma regra de alfa; celulas de borda puxam 50% para o pixel mais escuro (preserva contorno e silhueta); contraste x1,15. Tiras (compass/clock atlas 16xN) reduzem quadro a quadro (quadros continuam quadrados).
- `item:reducao-detalhe` (x0,5) e `item:reducao-detalhe-forte` (x0,9 + contraste 1,35): padroes finos (cacos de ceramica, moldes de bandeira, moldes de ferraria, mapas, arreios).
- `redesenho:corrente`, `redesenho:frasco-de-pocao`, `redesenho:flecha-com-pocao`: **redesenhados em 8x8** (a reducao automatica ficava ilegivel: elos viravam mancha, frascos perdiam o vidro, flechas perdiam a haste). Cores sempre extraidas do arquivo oficial correspondente.
- `minerio:*`: Ore Border (ver OTIMIZACOES.md).

## Revisao visual
Cada um dos 841 icones 16x16 (e os 4 atlas/32x32) foi conferido em folhas lado a lado (`docs/evidencias/itens_original_vs_8x8_folha1..5.png`, `ferramentas_armas_armaduras_original_vs_8x8.png`, `blocos_funcionais_original_vs_8x8.png`) por mim; metrica automatica (area, componentes) marcou 61 candidatos. **Limite real do 8x8**, aceito mas nao "resolvido": sementes, flores pequenas, petalas e caquinhos de ceramica perdem detalhes finos (padrao de cada caco fica sugerido, nao nitido); spawn eggs perdem as manchas pequenas. Nenhum e ilegivel como categoria, mas o julgamento estetico e meu: pode precisar de ajuste apos o teste no aparelho.

## Excecoes (5 de bloco), cada uma com motivo
| Arquivo | Motivo |
|---|---|
| `textures/blocks/end_portal.png`, `end_gateway.png` (16x17) | altura impar: reduzir desalinha quadros; shader especial |
| `textures/blocks/conduit_base.png` (24x12) | ja pequena; 12x6 perderia o desenho |
| `textures/blocks/conduit_open.png`, `conduit_closed.png` (8x8) | ja sao 8x8 |

## Fora do inventario por regra (documentado)
- **Armadura vestida** (`textures/models/armor`), elytra vestida, escudo e tridente (`textures/entity/*`): entidades/attachables, **inalterados**. O icone de inventario da armadura e item (convertido); a aparencia vestida nao. Teste negativo garante.
- **Mobs e personagens**: inalterados. Teste negativo garante.
- Blocos-entidade alem de bau/ender/armadilhado/shulker (camas, placas, bandeiras, sino, livro de encantamento, vaso): originais (modelo/UV nao verificados).
- `*_mers`, `*_normal`, `*_heightmap`, `texture_set.json` (RTX), particulas, `textures/environment`, `textures/misc`, `textures/ui`.
- Referencias do `item_texture.json` a `textures/entity/*` e `textures/blocks/*`: as de bloco estao cobertas; as de entidade ficam originais. 5 chaves apontam para arquivos ausentes no proprio sample oficial (`book_normal`, `camera`, `minecart_normal`, `red_shrub`, `shield`).

## Riscos declarados (nao testados no jogo)
- Baus/shulkers (entidade) e itens usados por attachables (`bow_*`, `crossbow_*` em `textures/items`) em 8x8: o Bedrock normalmente aceita resolucao diferente com mesma proporcao, mas **nao foi testado**. Ajuste: `ENTITY_BLOCKS` em `tools/inventory.py`; para arco/besta, excluir via `EXC`.
- Item `compass`/`clock`: atlas 16xN reduzido para 8x(N/2); quadros preservados por construcao, comportamento no jogo nao testado.
