# PROJECT_STATE - Avalon Bedrock Optimizer

> Fonte oficial de estado. Em uma nova conversa, leia este arquivo primeiro. Atualizado em 2026-12-06 (hotfix da validacao Windows).

- ETAPA_ATUAL: 0 - Infraestrutura e protecao (v0.1.1, correcoes da auditoria de seguranca)
- ULTIMA_ETAPA_CONCLUIDA: nenhuma. A Etapa 0 so conta como concluida depois que o usuario executar no Windows os testes pendentes (README, secao Verificacao) e enviar a saida.
- TAREFA_EM_ANDAMENTO: hotfix v0.1.1 (update_id `hotfix-0.1.1-windows-a`): corrige Write-JsonAtomic (File.Replace com backup nulo falha no Windows) e Compare-Tree (array vazio vira $null). Usuario deve aplicar e rodar `.\tests\Test-Infrastructure.ps1 -WriteReport`.
- ULTIMO_CHECKPOINT: git do usuario `e292023` / tag `cp-0000` (v0.1.1 original, validada parcialmente no Windows: C13, C16-C21 e C02/C07/C12/C14 falharam pelos defeitos A e B).
- PROXIMA_ACAO: aplicar o hotfix (relatorio `reports/sandbox/HOTFIX_WINDOWS_A.md`), rodar a suite e enviar a saida. Todos os casos sem FAIL (C04 pode ser SKIP) -> registrar no TEST_RESULTS/TASKS; so entao a Etapa 0 pode ser considerada concluida. Etapa 1 NAO iniciada.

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
| Modelo Python da gravacao atomica com queda em cada passo (`tests/model_atomic_write.py`) | aprovado (modelo, nao prova o PowerShell) |
| Test-Infrastructure.ps1 no Windows PowerShell 5.1 apos o hotfix | **NAO EXECUTADO (pendente)**. Antes do hotfix (usuario): falhas por A e B |
| Minecraft / dispositivo-alvo | nao aplicavel (nenhuma otimizacao existe) |

## Problemas conhecidos / limites
- O sandbox do Claude nao tem PowerShell: nada do hotfix foi executado aqui. Quem executa e o usuario no Windows.
- Janela residual de corrida com links; OneDrive "somente nuvem" e ignorado no backup; pastas vazias nao entram no backup.

## Tentativas que falharam / descartadas
- Rollback so em memoria (v0.1.0) nao cobre queda do processo -> substituido pela transacao persistente.
- Aceitar `scripts/` em qualquer atualizacao -> substituido por `kind=infrastructure`.
- `Remove-Item -Recurse` para limpar areas de trabalho -> `Remove-OwnedTree` (nao entra em links).

## Regra da etapa
Nenhuma otimizacao de Minecraft foi implementada. Nao avancar para a Etapa 1 antes da verificacao no Windows.
