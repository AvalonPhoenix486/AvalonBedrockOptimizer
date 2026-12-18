# Auditoria movel da v0.1.1 (2026-12-02)

Ambiente: sandbox Linux, SEM PowerShell e SEM Windows. Nada abaixo foi executado no Windows.
Base preservada: tag `audit2-base` (7b67a17); hashes em `reports/sandbox/hashes_audit2_start.sha256`
(ZIP v0.1.0 7d846188...f36; ZIP v0.1.1 9dd63637...1b6). Nenhum codigo .ps1 foi alterado nesta auditoria.

Metodo: leitura linha a linha de Common, Restore, Backup, Validate, Checkpoint (trecho), Apply-Update,
Test-Infrastructure, make_fixtures, model_recovery (estrutura). Gravidade = impacto sobre dados/recuperacao.

## Achados

| # | Gravidade | Achado | Evidencia | Correcao recomendada |
|---|---|---|---|---|
| 1 | ALTA (projeto) | A recuperacao depende dos scripts do proprio projeto. Numa atualizacao de INFRAESTRUTURA, o plano e aplicado em ordem alfabetica (`Apply-Update.ps1` antes de `Common.ps1`). Queda no meio deixa scripts de versoes misturadas; `-Recover` e `Restore.ps1` podem nem iniciar. | Apply-Update.ps1:555 (`Sort-Object`), :622 (laco), :323 (`-Recover` roda o script atual) | (a) aplicar `Common.ps1`/`Apply-Update.ps1` por ultimo; (b) recuperador independente com so uma dependencia. Ate la: procedimento manual (ARCHITECTURE, "Recuperacao de emergencia"). |
| 2 | MEDIA-ALTA | `Restore.ps1` recusa nomes que o Backup aceita: segmento com `~<digito>`, terminado em `.`/espaco, nomes reservados. Backup valido de projeto com `a~1.png` fica irrestauravel pelo script; o Backup nao avisa. | Common.ps1:96-99; Restore.ps1:92; Backup nao chama Test-SafeRelativePath | Aviso no Backup para nomes que o Restore recusaria; ou `-AllowShortNames` no Restore. Contorno: extrair o ZIP manualmente (Explorer) e conferir `.backup-manifest.sha256`. |
| 3 | MEDIA | ZIP de backup e criado direto com o nome final; queda deixa ZIP truncado com cara de backup (sem `.sha256`, sem linha em backups.csv). Validate o conta como backup. | Common.ps1:356; Validate.ps1:143 | Gravar em `<nome>.zip.partial` e renomear apos verificar. |
| 4 | MEDIA | `reports/TEST_RESULTS.json` (historico real, D-006) e regravado de forma NAO atomica pelo Validate; queda no meio trunca o arquivo. | Validate.ps1:232-233 (`Write-TextFileUtf8`); Test-Infrastructure.ps1:676 ja usa `Write-JsonAtomic` | Usar `Write-JsonAtomic` no Validate. |
| 5 | MEDIA (testes) | C08/C14 so conferem exit code 1; um ZIP ruim rejeitado por OUTRO motivo passa. Fixtures + espelho Python (`make_update.py verify`) foram escritos pelo mesmo autor: provam consistencia interna, nao o PowerShell. Sem ponto de falha para: queda durante o backup pre-update, entre `validating` e `committed`, durante gravacao do state.json. Checkpoint/Create-Handoff/Setup sem teste automatizado. | Test-Infrastructure.ps1:369,494; grep `Invoke-FaultPoint` (so apply_after_ready/begin/file, apply_before_validate, rollback_*, restore_after_file) | Exigir trecho da mensagem por fixture; novos pontos de falha; casos para Checkpoint com transacao pendente. |
| 6 | MEDIA | `Validate` percorre JSON com `Get-ChildItem -Recurse` (PS 5.1 segue juncoes/links de pasta), contra D-018; pode ler/travar fora do projeto. | Validate.ps1:89 | Usar `Get-ProjectFileList` e filtrar `*.json`. |
| 7 | BAIXA (doc divergente) | Docs diziam que Checkpoint "nao faz commit" com transacao pendente. Com `-Wip` ele faz commit mesmo assim (validacao falha ignorada) e depois o backup. Nao destroi dados. | Checkpoint.ps1:39-43 | DOC CORRIGIDA nesta auditoria (ARCHITECTURE/DECISIONS). |
| 8 | BAIXA | `Update-TxState` com state.json ilegivel regrava so os campos novos e perde `backup_path`/`backup_sha256` (fallback via backup some). Improvavel (escrita atomica). | Apply-Update.ps1:141-145 | Recusar regravar se o arquivo existe e esta ilegivel. |
| 9 | BAIXA | `File.Replace` sem nova tentativa: antivirus/indexador pode causar IOException numa transicao. Falha segura (rollback ou `-Recover`), mas pode derrubar atualizacao valida. | Common.ps1:693 | 3 tentativas com pausa curta. |
| 10 | BAIXA | Lista de extensoes executaveis incompleta (`.js .jse .wsh .url .pif .msc .cpl .chm`). Mitigado: todo ZIP exige hash do chat. | Apply-Update.ps1:81 | Trocar por lista de extensoes PERMITIDAS em atualizacao normal. |
| 11 | BAIXA | Limite de caminho do Restore ignora o sufixo `.partial_xxxxxxxx` (+17). Falha segura (PathTooLong, area limpa). | Restore.ps1:101 vs :109 | Somar 17. |
| 12 | BAIXA | Backup.ps1 nao respeita a trava de transacao: backup durante Apply captura estado intermediario. | Backup.ps1 (sem checagem) | Avisar se houver transacao incompleta. |
| 13 | BAIXA | Exclusoes silenciosas (`*.tmp`, `*.partial`, `_work`, `.cache`) nao entram em `.skipped.txt`; a regra do projeto pede "comprovadamente regeneraveis". | Common.ps1:25-26 | Registrar contagem; revisar a lista. |
| 14 | INFO | Atualizacao de infraestrutura e validada pelo Validate.ps1 NOVO (se for trocado, a rede de seguranca e a nova). Por desenho, autenticado pelo hash do chat. | Apply-Update.ps1:647 | Aceito (D-015/D-017). |
| 15 | INFO | Regex com `$` aceita `\n` final (update_id, versoes, sha256); comparacoes seguintes rejeitam, sem efeito pratico. | Apply-Update.ps1:460,471,492 | Usar `\z` se mexer no arquivo. |

Nenhum achado foi classificado como CRITICO com evidencia suficiente: nao ha perda de dado provada por leitura.
Por isso NENHUM script foi alterado (sem PowerShell aqui, uma edicao nao pode ser nem analisada pelo parser real;
um erro de sintaxe em Common.ps1 quebraria toda a infraestrutura). As correcoes 1-6 devem entrar numa v0.1.2 testada no Windows.

## O que se sustentou na leitura (sem achado)
- Ordem do protocolo: plano e rollback gravados antes do backup pre-update; `ready` so depois do backup; `applying` so depois; BEGIN gravado antes de cada copia. Queda em qualquer ponto cai em: nada tocado (descarta) ou tocado (restaura por SHA-256 real).
- Rollback idempotente: repetir apos queda nao duplica efeito (arquivo ja igual ao original e ignorado; copias extras em `preserved\` sao inofensivas); pastas criadas so removidas se vazias.
- Linha final truncada do journal ignorada; IGUAL nunca recebe BEGIN.
- Restore: validacao completa antes de gravar, staging irmao, hash na extracao e de novo no disco, promocao por rename, limpeza em falha; destino com link/juncao recusado.
- Backup: links/juncoes nunca seguidos e registrados; raiz de backups externa e sem links; nome unico por `CreateNew`; verificacao por releitura.
- Apply: manifesto estrito (campos, tipos, chave duplicada, 256 KB), limites com contagem real de bytes, infraestrutura exige flag + hash completo + ASCII + parser sem executar.

## Compatibilidade PS 5.1 / .NET (estatica, NAO executada)
- `File.Replace(tmp, dest, $null)`: valido; `$null` chega como null ao .NET. Observar na 1a execucao.
- `ExternalAttributes`: exige .NET 4.7.2+ (Windows 10 1803+); o codigo checa a propriedade e ignora se faltar. Mascara `-shr 16` sobre int64 trata o bit de sinal corretamente.
- `Environment.Exit(99)`: encerra sem finally (intencional, so com AVALON_FAULT); exit code chega via `-File`.
- ConvertFrom-Json do PS 5.1: limite de 2 MB nao e atingido (manifesto 256 KB, plan.json < 1 MB).
- Scripts ASCII + CRLF (lint no staging: aprovado). Caminhos: MAX_PATH 260 vale; falhas sao seguras.

## Testes
Executados (sandbox, 2026-12-02): `tests/make_fixtures.py` 48 fixtures, 0 divergencias (ESPELHO Python);
`tests/model_recovery.py` 352 cenarios, 0 falhas (MODELO); `tools/lint_ps1.py` 9 arquivos aprovados no staging CRLF (HEURISTICO).
Nada disso prova os scripts PowerShell. `Test-Infrastructure.ps1`: NAO EXECUTADO.

Obrigatorios no Windows: `.\tests\Test-Infrastructure.ps1 -WriteReport` (21 casos; SKIP de symlink nao conta); Setup.cmd; Validate;
Backup + Restore de um backup real; Checkpoint (inclusive com transacao pendente e `-Wip`); Create-Handoff; Apply-Update real e
`-Recover`; teste manual de `File.Replace`/`ExternalAttributes` (`$PSVersionTable`, `[Environment]::Version`, `(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full').Release` >= 461808).
