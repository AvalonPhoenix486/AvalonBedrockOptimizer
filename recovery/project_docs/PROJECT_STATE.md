# PROJECT_STATE - Avalon Bedrock Optimizer

> Fonte oficial de estado. Em uma nova conversa, leia este arquivo primeiro. Atualizado em 2026-12-03 (auditoria estatica complementar; codigo inalterado).

- ETAPA_ATUAL: 0 - Infraestrutura e protecao (v0.1.1, correcoes da auditoria de seguranca)
- ULTIMA_ETAPA_CONCLUIDA: nenhuma. A Etapa 0 so conta como concluida depois que o usuario executar no Windows os testes pendentes (README, secao Verificacao) e enviar a saida.
- TAREFA_EM_ANDAMENTO: usuario instalar v0.1.1 e rodar `.\tests\Test-Infrastructure.ps1 -WriteReport` + verificacao de backups.
- ULTIMO_CHECKPOINT: pacote v0.1.1 (ZIP + SHA-256 no chat). Historico Git no sandbox: 49117ad baseline v0.1.0 -> 26f502d WIP -> 9b6b2f1 pre-correcoes -> correcao v0.1.1. O Git real do usuario so existe apos o Setup (cp-0000).
- AUDITORIA_MOVEL (2026-12-02): relatorio em reports/sandbox/AUDITORIA_V0.1.1.md (15 achados, 0 criticos provados, nenhum .ps1 alterado). Base: tag audit2-base.
- AUDITORIA_COMPLEMENTAR (2026-12-03): reports/sandbox/AUDITORIA_V0.1.1_COMPLEMENTAR.md (Setup, Create-Handoff, model_recovery lidos; achado 1 = risco real condicional; achados 2-15 reclassificados; 8 novos achados baixos/info). Nada executado; nenhum .ps1 alterado; sem v0.1.2.
- ESTADO: CONGELADO em espera de validacao Windows (auditoria estatica ENCERRADA em 2026-12-03). Nenhum .ps1 alterado desde a tag audit2-base (7b67a17). v0.1.1 imutavel, SHA-256 do ZIP: 9dd6363724e580b7e59bae11e47a91ecbe139c5c2741833679ed95adfef851b6. Etapa 0 NAO concluida. Etapa 1 NAO iniciada. BLOQUEADOR: validacao no Windows.
- RISCO_ABERTO_PRINCIPAL: achado 1 (queda durante atualizacao de infraestrutura pode deixar Apply-Update/Common de versoes misturadas; `-Recover` e `Restore.ps1` podem nao iniciar). Correcao recomendada (D-023) so na v0.1.2, apos o Windows.
- PROXIMA_ACAO: ver secao PROXIMO PASSO.
- (historico) PROXIMA_ACAO anterior: aguardar a saida do Test-Infrastructure.ps1 e da verificacao; depois planejar v0.1.2 com as correcoes 1-6 da auditoria (recuperacao independente/ordem de scripts, Restore x nomes do Backup, ZIP .partial, TEST_RESULTS atomico, testes com motivo, Validate sem seguir links). Falhas -> corrigir antes de tudo. Tudo aprovado -> registrar no TEST_RESULTS/TASKS e so entao iniciar a Etapa 1.

## PROXIMO PASSO
A proxima acao operacional e a VALIDACAO WINDOWS da v0.1.1: instalar o ZIP (conferir o SHA-256 acima), executar a lista unica de docs/TASKS.md (secao "Pendentes de teste no Windows") e enviar a saida. Falhas -> corrigir antes de tudo. So depois: planejar a v0.1.2 (achado 1 primeiro) e, com a Etapa 0 verificada, a Etapa 1. Nada deve ser alterado antes disso.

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
