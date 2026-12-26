# Subpacks - contrato estavel

Limite real do Bedrock: **um subpack por vez** (nao ha combinacao). Por isso cada combinacao desejada e um subpack proprio. Estes quatro nomes de pasta e rotulos so mudam com decisao registrada em DECISIONS.md; o validador reprova qualquer outra lista.

| Rotulo no jogo | Pasta | Texturas de bloco | Minerios |
|---|---|---|---|
| Vanilla | `vanilla` | originais | originais |
| Performance (8x8) | `texturas_leves` | 84 em 8x8 | 8x8, sem contorno |
| Performance + Minerios | `texturas_leves_minerios` | 84 em 8x8 | 8x8, contorno 1 px |
| Visual | `minerios` | originais | 16x16, contorno 1 px |

Em todas: base comum (194 particulas neutralizadas, texturas de particula transparentes, 83 animacoes congeladas, agua clara, sem fog), ferramentas e demais itens originais.

- Personalizado: **nao viavel** (sem mistura de subpacks; o jogo nao permite escolher arquivos individuais). Nao criado.
- `vanilla` so contem `LEIA-ME.txt`. Motivo: nao foi possivel confirmar se "nenhum subpack" fica selecionavel quando o manifest declara subpacks. Se o jogo permitir, a opcao fica redundante mas inofensiva; nao testado no aparelho.
- Combinacoes testadas (estaticamente, `tools/validate_pack.py`): as 4 pastas, conteudo por pasta, Performance e Performance + Minerios com os mesmos 84+18 arquivos, Visual com exatamente os 18 minerios. Selecao no jogo: nao testada.
- Lista dos 84 arquivos 8x8: v0.2.0 (`tests/golden/v020_lite_files.txt`, 76) + `planks_*` (6) + `deepslate/deepslate` e `deepslate/cobbled_deepslate` (2). O validador exige que Performance contenha todos os 76 da v0.2.0.
