# Hotfix da validacao Windows (v0.1.1) - defeitos A e B

Origem: execucao real no Windows PowerShell 5.1.19041.6456 (CLR 4.0.30319.42000, Windows 10), commit `e292023`, tag `cp-0000`.
update_id: `hotfix-0.1.1-windows-a` (kind=infrastructure, requires_version 0.1.1). VERSION NAO muda (ver D-025).

## Causas
- **A. `Write-JsonAtomic` (scripts/Common.ps1)**: `[System.IO.File]::Replace($tmp, $Path, $null)` falha no Windows ("O caminho tem um formato invalido"), pois o PowerShell converte `$null` em texto vazio para parametros `string`. O primeiro `Update-TxState` (arquivo ainda inexistente, usa `Move`) funcionava; o segundo (arquivo existente, usa `Replace`) falhava. Efeito em cascata: C13, C16-C21 e a gravacao do relatorio.
- **B. `Compare-Tree` (tests/Test-Infrastructure.ps1)**: `return @($d)` com `$d` vazio e desenrolado pelo pipeline; o chamador recebe `$null` e `$diff.Count` falha sob `Set-StrictMode 2.0` (C02, C07, C12, C14). Todos os chamadores usam `.Count`/`-join` direto; os demais ajudantes de teste e todas as chamadas em scripts\ ja usam `@(...)`.

## Correcao
- A: troca com `File.Replace(tmp, destino, <destino>.bak_<id8>)` (backup exclusivo, mesma pasta, nome unico, nunca sobrescreve). Falha da troca: restaura o backup se o destino sumiu e preserva o backup; confere SHA-256 do arquivo final e so entao apaga o backup. `Read-JsonFile` le o `.bak_*` mais novo se o arquivo final estiver ausente (queda entre as duas trocas internas do `File.Replace`).
- B: `return ,$d` (vazio, unitario e multiplo viram sempre array para o chamador). Semantica da comparacao inalterada.
- Nada de protecao foi enfraquecido; nenhum teste removido ou rebaixado.

## Verificacao feita no sandbox do Claude (SEM PowerShell)
- `tools/lint_ps1.py`: aprovado (heuristico). `tests/model_atomic_write.py`: modelo com queda em cada passo, aprovado (nao prova o PowerShell).
- `tools/make_update.py verify` do pacote: ver relatorio de entrega.

## PENDENTE WINDOWS
`.\tests\Test-Infrastructure.ps1 -WriteReport` (C01-C21). Etapa 0 NAO concluida ate essa execucao sem FAIL.
