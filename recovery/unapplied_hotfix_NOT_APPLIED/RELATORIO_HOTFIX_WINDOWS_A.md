# Avalon Bedrock Optimizer - Relatorio do hotfix da validacao Windows (v0.1.1)

**Estado: correcao ESCRITA, NAO validada no Windows. Etapa 0 NAO concluida. Etapa 1 NAO iniciada.**
Pacote original v0.1.1 intacto: SHA-256 `9dd6363724e580b7e59bae11e47a91ecbe139c5c2741833679ed95adfef851b6` (116592 bytes, conferido antes de extrair). Sua instalacao nao foi tocada.

## 1. Causas
**A - `Write-JsonAtomic` (scripts/Common.ps1).** `File.Replace(tmp, destino, $null)`: o PowerShell converte `$null` em `""` para parametro `string`; o Windows rejeita ("O caminho tem um formato invalido"). Primeira gravacao de um `state.json` (arquivo ausente) usa `Move` e passa; a segunda (arquivo existente) usa `Replace` e falha. Logo `Update-TxState` falha na 2a fase -> C13, C16, C17-C21 em cascata; `-WriteReport` (tambem via `Write-JsonAtomic`) falha ao substituir TEST_RESULTS.json.
Outros usos: `File.Replace` so existe nesse ponto; `File.Move` so nele tambem (`Directory.Move` do Restore e na mesma pasta-pai, nao afetado). `Validate.ps1 -WriteReport` grava o relatorio com `Write-TextFileUtf8` (nao usa Replace; gravacao nao atomica ja conhecida - achado 4, nao alterada aqui).

**B - `Compare-Tree` (tests/Test-Infrastructure.ps1).** `return @($d)` com array vazio e desenrolado pelo pipeline -> chamador recebe `$null` -> `.Count` falha sob `Set-StrictMode 2.0` (C02, C07, C12, C14; tambem C03/C-restore/rollback que usam `.Count` direto). 16 chamadas, todas tratam o retorno como colecao (`.Count`, `-join`).
Varredura de outros retornos de array vazio: em `scripts\` todos os chamadores de `Get-ProjectFileList`, `Get-IncompleteTransactions`, `Read-JournalLines`, `Test-PathCollisions` ja usam `@(...)`; no teste, `Get-TxInfo`, `Get-PreUpdateBackups`, `Get-StagingResidue` sao chamados dentro de `@(...)`; `Get-ZipNames` e usado em `@($names | Where-Object ...)`; `Get-Tree` devolve hashtable (nao e desenrolada). Nenhum outro ponto com a mesma causa encontrado (analise estatica).

## 2. Correcao
- **A**: `File.Replace(tmp, destino, <destino>.bak_<8 hex>)` com nome unico (repete ate nao existir; nunca sobrescreve backup), mesma pasta. Se a troca lancar excecao: se o destino sumiu, devolve o backup; sempre preserva o backup e lanca erro descritivo. Depois da troca confere o SHA-256 do arquivo final contra os bytes gravados; so entao apaga o backup (falha ao apagar = aviso, nao erro). Operacao normal nao deixa residuo (`.new` e consumido, `.bak_*` apagado). Primeira gravacao continua `Move`.
- **Interrupcao abrupta** (modelo `tests/model_atomic_write.py`, queda apos cada passo): tmp parcial/completo -> destino intacto (antigo); queda entre as duas trocas internas do `File.Replace` -> destino ausente + `.bak_*` completo: `Read-JsonFile` agora le o `.bak_*` mais novo (antes devolveria `$null`/"sem-estado"); queda apos a troca -> destino novo, `.bak_*` residual (inofensivo, preservado). Garantia anterior mantida: JSON definitivo nunca parcial. Residuo `.bak_*` apos queda nao e apagado automaticamente (decisao conservadora).
- **B**: `return ,$d`. Comparacao inalterada; vazio, unitario e multiplo chegam sempre como array.
- Nenhuma protecao enfraquecida (SHA-256, manifestos, limites, traversal, links/juncoes, journal, rollback, recuperacao, protecao dos scripts centrais); nenhum teste removido ou rebaixado.

## 3. Arquivos alterados (8)
scripts/Common.ps1 (A) | tests/Test-Infrastructure.ps1 (B) | tests/model_atomic_write.py (novo, modelo) | docs/ARCHITECTURE.md, DECISIONS.md (D-025, D-026), PROJECT_STATE.md, TASKS.md | reports/sandbox/HOTFIX_WINDOWS_A.md (novo).
**Versao**: VERSION continua 0.1.1. Nao criei versao oficial: so dois arquivos de codigo mudam, as fixtures dependem de VERSION (requires_version) e a validacao que voce fez e do mesmo numero; o pacote e identificado por `update_id=hotfix-0.1.1-windows-a`, tag `hotfix-windows-a` (sandbox) e pelo SHA-256. Se preferir 0.1.2, e preciso regenerar as 48 fixtures - diga e eu faco.
`reports/TEST_RESULTS.json` nao entra no pacote (protegido, D-006).

## 4. Diff completo
Arquivo anexo `hotfix_windows_a_completo.diff` (256 linhas; 140 insercoes, 14 remocoes). Trechos de codigo: Common.ps1 `Write-JsonAtomic`/`Read-JsonFile` (acima) e `Compare-Tree`: `return @($d)` -> `return ,$d` (+ comentario).

## 5. Testes
| Item | Resultado | Natureza |
|---|---|---|
| lint_ps1.py (9 .ps1; ASCII, CRLF, balanceamento) | aprovado | estatico heuristico, nao e o parser |
| model_atomic_write.py (queda nos passos 0-4, falha do Replace, regravacao, sem residuo) | 17 verificacoes aprovadas | MODELO Python, nao prova o PowerShell |
| make_update.py verify do pacote (infrastructure, 8 arquivos) | OK | espelho das regras |
| C01 ... C21 (Test-Infrastructure.ps1) | **NAO EXECUTADOS** - sem Windows PowerShell 5.1 aqui | **PENDENTE WINDOWS** |

Expectativa por analise (NAO e resultado): C02/C07/C12/C14 dependiam so de B; C13, C16-C21 dependiam de A; C01, C03, C05, C06, C08-C11, C15 nao dependiam de A/B (se falharem, e outra causa). C04 pode ficar SKIP sem privilegio de link simbolico. Suite NAO declarada aprovada.

## 6. Pacote
`Avalon_hotfix_0.1.1_windows-a.zip` - 35231 bytes - SHA-256 `70718acf8c4ba49f10d7c97dd29504240eed4b7a3a73d7c3620838fcfd54f39e` (kind=infrastructure, requires_version 0.1.1).

## 7. Como aplicar e validar (PowerShell, na pasta do projeto)
O `Apply-Update.ps1` instalado tambem usa o `Write-JsonAtomic` defeituoso: uma aplicacao real falharia na 2a fase. Use `-DryRun` para verificar e copie os arquivos com conferencia de hash.
```powershell
cd C:\Dev\AvalonBedrockOptimizer          # ajuste para a sua pasta
.\scripts\Backup.ps1 -Label pre-hotfix-a  # backup ANTES (confira que terminou sem erro)
$zip = "$env:USERPROFILE\Downloads\Avalon_hotfix_0.1.1_windows-a.zip"
$sha = '70718acf8c4ba49f10d7c97dd29504240eed4b7a3a73d7c3620838fcfd54f39e'
if ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() -ne $sha) { throw 'SHA-256 do ZIP nao confere' }
.\scripts\Apply-Update.ps1 -UpdateZip $zip -ExpectedSha256 $sha -AllowInfrastructure -DryRun   # so verifica, nao altera
$tmp = Join-Path $env:TEMP ('avalon_hotfix_' + [guid]::NewGuid().ToString('N').Substring(0,8))
Expand-Archive -LiteralPath $zip -DestinationPath $tmp
$m = Get-Content -LiteralPath (Join-Path $tmp 'UPDATE_MANIFEST.json') -Raw | ConvertFrom-Json
foreach ($f in $m.files) {
  $src = Join-Path $tmp ($f.path.Replace('/','\'))
  if ((Get-FileHash $src -Algorithm SHA256).Hash.ToLower() -ne $f.sha256) { throw "hash divergente: $($f.path)" }
}
foreach ($f in $m.files) {
  $src = Join-Path $tmp ($f.path.Replace('/','\')); $dst = Join-Path (Get-Location) ($f.path.Replace('/','\'))
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
  Copy-Item -LiteralPath $src -Destination $dst -Force
}
.\scripts\Validate.ps1                       # se acusar transacao pendente: .\scripts\Apply-Update.ps1 -Recover
.\tests\Test-Infrastructure.ps1 -WriteReport # C01-C21; envie a saida completa e reports\TEST_RESULTS.json
```
A pasta `$tmp` em `%TEMP%` pode ser apagada depois, manualmente. Se algo falhar, restaure com o ZIP do backup `pre-hotfix-a` (`Restore.ps1 -Backup ... -Destination <pasta nova>`). Depois da suite sem FAIL: `.\scripts\Checkpoint.ps1 -Message "hotfix Windows A/B"`.
