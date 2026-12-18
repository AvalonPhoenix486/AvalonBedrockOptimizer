# Auditoria estatica complementar da v0.1.1 (2026-12-03)

Estado: CONCLUIDA (analise estatica). Nenhum codigo alterado; v0.1.1 imutavel. Etapa 0 NAO concluida; Etapa 1 NAO iniciada.
Preservados: tag `audit2-base` (7b67a17); commit da auditoria anterior 00a2fa0; ZIPs v0.1.0/v0.1.1 e relatorio AUDITORIA_V0.1.1.md intactos.
Tudo abaixo e leitura de codigo. "PENDENTE WINDOWS" = depende de execucao real; nada foi executado em PowerShell.

Arquivos lidos integralmente: scripts/Setup.ps1 (104 linhas), scripts/Create-Handoff.ps1 (144), tests/model_recovery.py (377).
Relidos para cruzar: Common.ps1, Apply-Update.ps1, Restore.ps1, Validate.ps1, Backup.ps1, trecho de Checkpoint.ps1, tools/make_update.py (regras), README.md (execucao), docs.

## 1. Auditoria dos tres arquivos

### Setup.ps1
- Responsabilidade: requisitos -> Unblock-File dos scripts -> pasta de backups (teste de escrita) -> git init/config -> Validate -> Checkpoint (`cp-0000`). Entradas: -ProjectRoot, -BackupRoot, -SkipCheckpoint. Saida: exit 0/1. Dependencias: Common.ps1, Validate.ps1, Checkpoint.ps1 (processos filhos).
- Erros: try/catch geral -> exit 1; Unblock-File isolado em try (aviso). Validate falho aborta antes do checkpoint.
- Atomicidade/interrupcao: nao ha estado proprio. Idempotente (re-executar e seguro). Unico residuo possivel de queda: `.write-test-<guid>` na pasta de backups (inofensivo; nao casa `Avalon_*.zip`).
- Transacoes: nao pega a trava; transacao incompleta e detectada indiretamente (Validate falha `transacao.pendente` -> Setup para com mensagem generica "Validate reportou falhas").
- Git: `git config core.autocrlf false` e user.name/email locais sao gravados no repositorio do usuario a cada execucao (nao documentado em ARCHITECTURE). Re-executar Setup cria novo checkpoint e commita qualquer alteracao pendente com a mensagem "Etapa 0: infraestrutura inicial" (confirmado estaticamente; baixa).
- PS 5.1: construcoes validas (Unblock-File PS 3+). `$un.Output[0]` protegido por curto-circuito em StrictMode. Sem inconsistencia relevante com os docs.
- Achados: S-1 (baixa) mensagem generica quando a causa e transacao pendente; S-2 (baixa) config Git nao documentada. Unblock-File so cobre scripts\*.ps1 (nao tests\); falso positivo como problema, pois o README manda usar `Set-ExecutionPolicy -Scope Process Bypass` (README:20), que ignora a marca de origem.

### Create-Handoff.ps1
- Responsabilidade: ZIP de continuidade em `<Backups>\handoffs` com HANDOFF_INFO.md (versao, git, transacoes incompletas, ultimas linhas dos CSV, listas incluidos/excluidos). Entradas: -Only, -IncludeBinaries, -MaxFileKB, -Note, -OutputDir, -BackupRoot. Dependencias: Common.ps1 (New-ZipWithManifest, Test-ZipAgainstManifest, Get-IncompleteTransactions, Get-ProjectFileList).
- Erros: try/catch -> exit 1; verificacao por releitura; ZIP reprovado e mantido (sem apagar).
- Atomicidade: ZIP criado direto no nome final (mesmo defeito do achado 3): queda deixa ZIP truncado em `handoffs\` sem `.sha256`. Nada consome essa pasta, risco baixo.
- Interacao: apenas leitura de transacoes (nao bloqueia, nao pega trava): lista transacoes incompletas e manda rodar -Recover; porem os arquivos incluidos podem ser o estado intermediario (confirmado; baixa).
- Links: usa Get-ProjectFileList (nao segue links) e confere OutputDir/ancestrais. Correto.
- Achados novos: H-1 (baixa) `Get-Content -Tail 3` sem `-Encoding` le CSV gravado em UTF-8 sem BOM como ANSI no PS 5.1: acentos de mensagens de checkpoint viram mojibake no HANDOFF_INFO.md (Add-CsvLogLine grava UTF-8; so cosmetico). H-2 (baixa) se o projeto tiver `HANDOFF_INFO.md` na raiz, o ZIP teria entrada duplicada; a verificacao reprova e o ZIP fica em `handoffs\`. H-3 (info) o pacote tem `.backup-manifest.sha256` e e aceito por Restore.ps1 como se fosse backup, mas e parcial (sem binarios/.git); nome `Avalon_handoff_*` em subpasta evita confusao no Validate.
- Docs: consistente com ARCHITECTURE (sem .git/binarios/backups) e com as instrucoes (secao 9).

### model_recovery.py
- Responsabilidade: modelo Python do protocolo (apply/recover) com queda injetada em cada passo (primitivas com `tick`), linha de journal truncada, falha de rollback, rollback corrompido, queda dentro da recuperacao. Invariante: arvore (arquivos + pastas) == original. Ele proprio declara que NAO prova o PowerShell.
- Divergencias do modelo em relacao ao PowerShell (confirmadas por leitura): (a) fallback do pre-update e uma pasta copiada, nao um ZIP com SHA-256 do backup + extracao; (b) `copytree` do backup e um passo unico: nao modela ZIP parcial nem backup longo; (c) `os.replace` assumido atomico, como File.Replace; (d) nao ha Assert-DestSafe, project_root, preserved\ com GUID, trava, nem o caminho de excecao (`catch` -> discarded/rollback) fora da validacao; (e) **o modelo assume que o codigo de recuperacao e sempre o mesmo e esta integro: nao cobre troca dos proprios scripts (achado 1)**; (f) sem estado corrompido (state/plan ilegiveis). Conclusao: 352 cenarios aprovam o desenho do algoritmo, nao a implementacao; nada contradiz a classificacao D-021.
- Sem erro encontrado no modelo.

## 2. Achado 1 - ordem de aplicacao de scripts de infraestrutura

Veredito: RISCO REAL, CONDICIONAL (confirmado estaticamente).
- Ordem de aplicacao = ordem do plano = `Sort-Object` dos caminhos (Apply-Update.ps1:555, laco :622): scripts/Apply-Update, Backup, Checkpoint, Common, Create-Handoff, Restore, Setup, Validate, depois Setup.cmd. Reversao do rollback e a ordem inversa (:238), terminando em Apply-Update.
- O que NAO e afetado: falha comum (excecao, Validate reprovado, rollback automatico) - o rollback roda no MESMO processo, cujo codigo (Apply-Update + Common) ja esta em memoria; o PowerShell le o .ps1 inteiro ao iniciar (arquivo substituido durante a execucao nao muda o processo; PENDENTE WINDOWS: confirmar que a copia sobre script em uso nao e bloqueada).
- O que e afetado: QUEDA ABRUPTA (energia, fechar o PowerShell, Environment.Exit) com o disco em estado misto. `-Recover` (Invoke-RecoverFlow/Invoke-TxRollback) e executado a partir de scripts\Apply-Update.ps1 + Common.ps1 DO DISCO. Janela perigosa: apos Apply-Update.ps1 NOVO e antes de Common.ps1 NOVO (e, na reversao, durante a restauracao de Common antes de Apply-Update). Se o Apply novo usar funcao/constante/formato inexistente no Common antigo (ou vice-versa), `-Recover` falha na partida; a transacao fica incompleta, e Apply/Validate/Checkpoint continuam bloqueados. Se a atualizacao mexer so em um script ou mantiver interfaces, nada acontece: o risco cresce justamente quando ha mudanca coordenada (como sera a v0.1.2).
- Restore.ps1: depende de Common.ps1 e esta no mesmo conjunto; `Show-ManualRecovery` (Apply-Update.ps1:288-297) indica Restore.ps1 como recuperacao manual, que pode estar quebrado pelo mesmo motivo. Backup.ps1/Validate.ps1 tambem.
- Tambem afetado: apos COMMIT, `-Recover` nunca roda (terminal), mas uma atualizacao de infraestrutura aprovada pelo parser e pelo Validate novo e ainda assim defeituosa em outro ponto deixa o projeto com scripts ruins; a defesa e o rollback automatico (Validate falha) e o backup pre-update.
- Mecanismos que ja reduzem: flag + SHA-256 completo + ASCII + parser sem executar (so sintaxe); rollback automatico no processo antigo; backup pre-update verificado; `rollback\` guarda os originais substituidos; documentei o procedimento manual (ARCHITECTURE, "Recuperacao de emergencia"). Nenhum mecanismo garante conjunto coerente nem executa a recuperacao com o codigo ANTIGO. Nenhum teste cobre (C16 usa script novo isolado; C19 so atualizacao normal; o modelo nao cobre).
- Correcao arquitetural minima recomendada (v0.1.2, NAO implementada):
  1. Para `kind=infrastructure`, antes do primeiro BEGIN, copiar scripts\ inteiro para `<tx>\scripts_old\` e registrar os hashes no plan.json.
  2. `Show-ManualRecovery` e o README passam a imprimir o comando exato que roda a recuperacao com o codigo antigo e coerente: `powershell -NoProfile -ExecutionPolicy Bypass -File "<tx>\scripts_old\Apply-Update.ps1" -Recover -ProjectRoot "<projeto>" -BackupRoot "<backups>"`. (Apply-Update ja aceita -ProjectRoot/-BackupRoot e le Common.ps1 de `$PSScriptRoot`, entao a copia e autossuficiente.)
  3. Opcional e barato: aplicar Apply-Update.ps1 e Common.ps1 por ultimo na ordem do plano.
  4. Teste novo (Windows): infraestrutura que altera Common.ps1 + Apply-Update.ps1 com queda em `apply_after_file:1` e recuperacao pelo comando do item 2; mais um caso de modelo com "versao do recuperador" misturada.
  Justificativa: nao duplica logica (usa o proprio script antigo), nao muda formato de transacao, cabe em ~20 linhas.

## 3. Reclassificacao dos achados 2-15

| # | Classificacao | Acao |
|---|---|---|
| 2 (~N / nomes que o Restore recusa) | confirmado estaticamente (Test-SafeRelativePath so e chamado por Apply-Update e Restore; Backup nao) | codigo + teste + doc |
| 3 (ZIP de backup com nome final) | confirmado (Common.ps1:356) | codigo + teste (queda no backup) |
| 4 (TEST_RESULTS nao atomico) | confirmado (Validate.ps1:232-233) | codigo |
| 5 (testes so conferem exit code; sem teste de Checkpoint/Handoff/Setup; pontos de falha ausentes) | confirmado (Test-Infrastructure.ps1:369,494; nenhum caso chama esses scripts) | teste |
| 6 (Validate segue junctions) | parcialmente confirmado: o codigo usa Get-ChildItem -Recurse (confirmado); o comportamento do cmdlet no PS 5.1 vem de conhecimento, nao de execucao (PENDENTE WINDOWS) | codigo + teste |
| 7 (Checkpoint -Wip commita com transacao pendente) | confirmado (Checkpoint.ps1:39-43); doc ja corrigida | teste (Windows) |
| 8 (Update-TxState perde campos se state.json ilegivel) | confirmado no codigo; improvavel por escrita atomica; nao reproduzivel por leitura | codigo (baixa prioridade) |
| 9 (File.Replace sem retry) | parcialmente confirmado: ausencia de retry confirmada; falha por antivirus nao reproduzivel por leitura (PENDENTE WINDOWS) | codigo (opcional) |
| 10 (extensoes executaveis) | confirmado (Apply-Update.ps1:81) | codigo (lista de permitidas) |
| 11 (limite de caminho do Restore) | confirmado: stage = dest + 17 caracteres (Restore.ps1:109) contra limite 250 (:101) | codigo (1 numero) |
| 12 (Backup sem checar transacao) | confirmado | codigo (aviso) |
| 13 (exclusoes silenciosas) | confirmado (Common.ps1:25-26) | doc + decisao |
| 14 (Validate novo valida infra) | confirmado como desenho; nao e defeito | nenhuma (documentado) |
| 15 (regex com `$` aceita `\n` final) | confirmado e agravado: o espelho Python usa `re.fullmatch` (make_update.py:184,194), mais estrito que o PowerShell -> divergencia espelho x PS | codigo (`\z`) + teste/fixture |

## 4. Novos achados (busca focada)

| # | Gravidade | Achado | Acao |
|---|---|---|---|
| N-1 | baixa | `Test-IsReparse` devolve `$false` quando `GetAttributes` lanca excecao (Common.ps1:110): falha ABERTA da checagem de link (caminho longo/acesso negado). Operacoes seguintes tendem a falhar tambem; nao ha caso em que escreva atraves de link provado. | codigo |
| N-2 | baixa/usabilidade | Checagem de ancestrais e assimetrica: backups/restore/handoff verificam do raiz da unidade ate o item (`Test-NoReparseInPath` com GetPathRoot), a raiz do projeto so o proprio item (`Assert-NotReparse`). Usuario com pasta ancestral em juncao (ex.: `C:\Dev` -> outro disco) tem Setup recusado no backup ("passa por um link"). Falha segura e com mensagem. Se a raiz do OneDrive e ponto de reanalise: PENDENTE WINDOWS. | doc + teste |
| N-3 | baixa | Residuos que sobrevivem a queda e sao inofensivos: `*.zip` truncado (backup e handoff), `state.json.new`/`plan.json.new`, `.write-test-*`, `staging\upd_*` (so este tem aviso no Validate), `*.partial_*` do Restore (marcador), `tx\fromzip\`, `tx\preserved\`. Nada e apagado automaticamente (coerente com a regra), mas so alguns sao avisados. | doc / aviso no Validate |
| N-4 | baixa | Mojibake no HANDOFF_INFO (H-1) e duplicidade de nome (H-2). | codigo |
| N-5 | info | Divergencias espelho Python x PowerShell: `fullmatch` x `$` (achado 15); `json.loads` aceita `NaN`/`Infinity`, ConvertFrom-Json do PS 5.1 nao (mirror mais permissivo, direcao segura para rejeicao); regras de nome seguro (`~\d`, reservados, `:`, ponto/espaco final) conferidas e equivalentes. | teste |
| N-6 | info | Se `Update-TxState committed` falhar (AV) apos Validate aprovado, o catch faz rollback de uma atualizacao valida (falha segura, resultado exit 2). | doc |
| N-7 | info | Nenhum `Move`/rename entre volumes: Write-JsonAtomic e Restore (stage irmao) ficam no mesmo diretorio; Apply usa copia. Sem risco de rename cross-volume. | nenhuma |
| N-8 | info | Caminhos com `[ ]`, espacos, acentos: o codigo usa `-LiteralPath`/.NET e nao globa; argumentos de processo filho passam por `&` (aspas automaticas). Nao ha caso comprovado de falha; teste Windows recomendado com pasta de projeto contendo espaco, acento e `[`. | teste |

Sem falha silenciosa nova alem de N-1; os `catch {}` vazios (rmdir do rollback, Remove-TxNewDir, Get-ReparseKind) sao intencionais.

## 5. Decisao sobre v0.1.2
Nenhuma correcao e demonstravel e segura SEM parser/execucao: o conserto do achado 1 mexe no fluxo de transacao e todas as demais tocam Common.ps1 (usado por tudo). Portanto NENHUM codigo foi alterado e nenhuma v0.1.2 foi criada. Ordem recomendada para a v0.1.2: (1) achado 1 (itens 1-2); (2) achados 3 e 4; (3) achado 2 (aviso no Backup); (4) achados 11, 15, N-1; (5) testes de motivo/fixtures e casos Checkpoint/Handoff. Cada item exige validacao no Windows antes de ser declarado pronto.

## 6. Testes realmente executados nesta passagem
Nenhum. Leitura estatica apenas. (Estado conhecido da passagem anterior: 48 fixtures, 352 cenarios e lint heuristico aprovados no sandbox; nenhum prova o PowerShell. `Test-Infrastructure.ps1`: NAO EXECUTADO.)

## 7. Obrigatorio no Windows (alem da lista anterior)
- Test-Infrastructure.ps1 -WriteReport; Setup.cmd; Validate; Backup+Restore real; Checkpoint (com transacao pendente, com e sem -Wip); Create-Handoff (acentos no HANDOFF_INFO); Apply-Update real e -Recover.
- Copiar arquivo sobre um .ps1 em execucao (File.Copy overwrite) e confirmar que o processo continua.
- Get-ChildItem -Recurse atravessando juncao (achado 6); atributos da raiz do OneDrive (N-2).
- Backup+Restore de projeto com nome `a~1.txt` (achado 2); caminho com espaco, acento e `[`.
- Apos a v0.1.2: caso de infraestrutura com queda e recuperacao pelo `scripts_old\`.
