# Subpacks - contrato estavel

Limite real do Bedrock: **um subpack por vez** (nao ha combinacao). Por isso cada combinacao desejada e um subpack proprio. Estes quatro nomes de pasta e rotulos so mudam com decisao registrada em DECISIONS.md; o validador reprova qualquer outra lista.

| Rotulo no jogo | Pasta | Texturas de bloco | Minerios |
|---|---|---|---|
| Vanilla | `vanilla` | originais | originais |
| Performance (8x8) | `texturas_leves` | 2270 em 8x8 (blocos e itens) | 8x8, sem contorno |
| Performance + Minerios | `texturas_leves_minerios` | 2270 em 8x8 | 8x8, Ore Border 1 px |
| Visual | `minerios` | originais | 16x16, Ore Border 1 px |

Em todas: base comum (194 particulas neutralizadas, texturas de particula transparentes, 83 animacoes congeladas, agua clara, sem fog), itens (ferramentas, armas, armaduras, alimentos) originais no Vanilla e no Visual; 8x8 nos dois Performance.

- Personalizado: **nao viavel** (sem mistura de subpacks; o jogo nao permite escolher arquivos individuais). Nao criado.
- `vanilla` so contem `LEIA-ME.txt`. Motivo: nao foi possivel confirmar se "nenhum subpack" fica selecionavel quando o manifest declara subpacks. Se o jogo permitir, a opcao fica redundante mas inofensiva; nao testado no aparelho.
- Combinacoes testadas (estaticamente, `tools/validate_pack.py`): as 4 pastas, conteudo por pasta, Performance e Performance + Minerios com os mesmos arquivos (inventario oficial inteiro), Visual com exatamente os 21 minerios. Selecao no jogo: nao testada.
- Conjunto 8x8: descoberto automaticamente (docs/COBERTURA_TEXTURAS.md); a lista manual de 84 da v0.4.0 foi abandonada (D-050).
