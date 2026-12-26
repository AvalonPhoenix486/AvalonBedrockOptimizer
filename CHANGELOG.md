# Changelog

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
