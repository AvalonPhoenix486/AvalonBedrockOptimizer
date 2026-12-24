# PROJECT_STATE - Avalon Bedrock Optimizer

> Fonte oficial de estado. Atualizado em 2026-12-24. Branch de trabalho: `dev/resource-pack` (main intocada em 07e9522).

- ETAPA_ATUAL: Etapa 1 - Resource Pack (v0.1.0 do pack gerado e validado estaticamente).
- INFRA v0.1.2: APROVADA no Windows PowerShell 5.1 (GitHub Actions run 51659883044): C01-C32 = 32 PASS, 0 FAIL, 0 SKIP. Candidato d97abbc; scripts/ identico a 5ce17b6. Rodada 1 (f109b19) falhou so por bug do teste C29, corrigido. VERSION do projeto nao alterado (0.1.1).
- PACK 0.1.0: `dist/AvalonBedrockOptimizer.mcpack` (237 arquivos): 187 particulas neutralizadas, 83 flipbooks congelados, subpacks fog 2/3/4 chunks. Ver docs/OTIMIZACOES.md. Validacao ESTATICA aprovada (tools/validate_pack.py + workflow Build Resource Pack). NAO testado no Minecraft, NAO testado no OPPO A6x, FPS NAO medido.
- PROXIMA_ACAO: usuario instala o .mcpack (docs/INSTALACAO_ANDROID.md) e informa: importou? aviso de erro? subpacks apareceram? FPS subjetivo. Depois: reducao seletiva de texturas (precisa PNG oficiais), entidades, ajuste da lista de particulas mantidas.
- Pendente: versao estavel do Android exata (min_engine_version 1.20.0 e uma escolha conservadora nao verificada).

## O que mudou na v0.1.1 (auditoria)
1. Apply-Update em TRANSACAO persistente fora do projeto (state.json atomico, plan.json, journal write-ahead, rollback, backup pre-update) + `-Recover` idempotente; transacao incompleta bloqueia Apply/Validate/Checkpoint (D-013, D-014).
2. Backup nao segue links/juncoes de arquivo ou pasta; raiz do projeto/pasta de backups com link sao recusadas; ignorados vao para `.skipped.txt` (D-018).
3. Restore: destino/ancestrais sem link, limites, duplicatas e colisoes, staging irmao e promocao so apos conferir todos os hashes (D-019, D-020).
4. Atualizacao `normal` x `infrastructure`: scripts centrais protegidos; manifesto unico, <=256 KB, campos/tipos estritos; DryRun/sem mudancas limpam e registram (D-015).
5. Origem do ZIP autenticada pelo hash do chat (`-ExpectedSha256`); ZIP copiado antes de verificar; nada executado antes da checagem estatica (D-017).
6. Testes: 48 fixtures, `tests/Test-Infrastructure.ps1` (Windows, 21 casos), `tests/model_recovery.py` (modelo, sandbox) (D-016, D-021).

## Testes
| Tipo | Resultado |
|---|---|
| Lint estatico (9 .ps1) no sandbox | aprovado (heuristico, nao e o parser do PowerShell) |
| Espelho Python das regras: 48 fixtures | aprovado (nao prova o PowerShell) |
| Modelo Python do protocolo de transacao: 352 cenarios de queda | aprovado (modelo, nao prova o PowerShell) |
| Test-Infrastructure.ps1 e demais scripts no Windows PowerShell 5.1 | **NAO EXECUTADO (pendente)** |
| Minecraft / dispositivo-alvo | nao aplicavel (nenhuma otimizacao existe) |

## Problemas conhecidos / limites
- Nenhum script PowerShell foi executado: o sandbox nao tem PowerShell. Pontos de atencao em TEST_RESULTS.json (`pending_windows_tests`).
- Janela residual de corrida com links; OneDrive "somente nuvem" e ignorado no backup; pastas vazias nao entram no backup.

## Tentativas que falharam / descartadas
- Rollback so em memoria (v0.1.0) nao cobre queda do processo -> substituido pela transacao persistente.
- Aceitar `scripts/` em qualquer atualizacao -> substituido por `kind=infrastructure`.
- `Remove-Item -Recurse` para limpar areas de trabalho -> `Remove-OwnedTree` (nao entra em links).

## Regra da etapa
Nenhuma otimizacao de Minecraft foi implementada. Nao avancar para a Etapa 1 antes da verificacao no Windows.
