# PROJECT_STATE - Avalon Bedrock Optimizer

> Fonte oficial de estado. Em uma nova conversa, leia este arquivo primeiro. Atualizado em 2026-12-01 (correcoes da auditoria, v0.1.1).

- ETAPA_ATUAL: 0 - Infraestrutura e protecao (v0.1.1, correcoes da auditoria de seguranca)
- ULTIMA_ETAPA_CONCLUIDA: nenhuma. A Etapa 0 so conta como concluida depois que o usuario executar no Windows os testes pendentes (README, secao Verificacao) e enviar a saida.
- TAREFA_EM_ANDAMENTO: usuario instalar v0.1.1 e rodar `.\tests\Test-Infrastructure.ps1 -WriteReport` + verificacao de backups.
- ULTIMO_CHECKPOINT: pacote v0.1.1 (ZIP + SHA-256 no chat). Historico Git no sandbox: 49117ad baseline v0.1.0 -> 26f502d WIP -> 9b6b2f1 pre-correcoes -> correcao v0.1.1. O Git real do usuario so existe apos o Setup (cp-0000).
- V0.1.2 (2026-12-21): achado 1 implementado em branch local `v0.1.2-infra-recovery` (base main 07e9522), NAO aprovado: sem PowerShell no sandbox, so lint estatico + modelo Python (363 cenarios) rodaram. Aprovacao exige CI/Windows 5.1 com C01-C26 sem FAIL. Evidencia anterior (main 07e9522): CI run 50322646453 = C01-C21 PASS (log; JSON do artefato nao obtido).
- ORDEM 04 (2026-12-22): correcoes da auditoria adversarial (D2 verificacao de scripts\ pos-recuperacao com exit 4; D3 fallback seguro PS-A/PS-B com evidencia; D4 sem plan.json; D5 C26 reescrito com Invoke-Native; D1 docs; R5 dirs vazios fora (D-029); R6 cruzamento plano x sums; R7 sobras fora do snapshot) no mesmo branch local, commit proprio, NAO aprovada: novos testes C26-C30 (PowerShell) nunca executados; so lint + modelo Python.
- PROXIMA_ACAO: aguardar a saida do Test-Infrastructure.ps1 e da verificacao. Falhas -> corrigir antes de tudo. Tudo aprovado -> registrar no TEST_RESULTS/TASKS e so entao iniciar a Etapa 1.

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
