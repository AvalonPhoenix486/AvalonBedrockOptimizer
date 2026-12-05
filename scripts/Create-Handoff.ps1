<#
.SYNOPSIS
  Prepara um pacote de continuidade (ZIP) para enviar ao Claude em uma nova conversa.
.DESCRIPTION
  Inclui: documentacao e estado, scripts, testes, codigo/recursos de texto, VERSION e um HANDOFF_INFO.md
  (versao, Git, alteracoes nao commitadas, ultimos checkpoints/backups, lista de arquivos).
  Exclui: .git, dist, caches/temporarios, backups, binarios (ZIP, mcpack, PNG, TGA, OGG, EXE...) e
  arquivos acima de -MaxFileKB. O ZIP e gravado FORA do projeto (<BackupRoot>\handoffs).
.PARAMETER Only
  Padroes (com curingas) de caminhos relativos para um pacote parcial. Ex.: 'docs/*','src/rp/*'.
.PARAMETER IncludeBinaries
  Inclui tambem os arquivos binarios (texturas, etc.).
.PARAMETER Note
  Rotulo curto no nome do arquivo.
.EXAMPLE
  .\scripts\Create-Handoff.ps1
.EXAMPLE
  .\scripts\Create-Handoff.ps1 -Only 'docs/*','scripts/Apply-Update.ps1' -Note so-docs
#>
[CmdletBinding()]
param(
    [string[]]$Only = @(),
    [switch]$IncludeBinaries,
    [int]$MaxFileKB = 512,
    [string]$Note = '',
    [string]$OutputDir = '',
    [string]$ProjectRoot = '',
    [string]$BackupRoot = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
$ProjectRoot = (Resolve-FullPath $ProjectRoot).TrimEnd('\')

try {
    $br = Get-BackupRoot $ProjectRoot $BackupRoot
    if (-not $OutputDir) { $OutputDir = Get-SafeSubDir $br 'handoffs' }
    $OutputDir = (Resolve-FullPath $OutputDir).TrimEnd('\')
    if ((Test-PathInside $OutputDir $ProjectRoot) -or (Test-PathInside $ProjectRoot $OutputDir)) { throw 'A pasta de saida nao pode ficar dentro do projeto.' }
    if (-not [System.IO.Directory]::Exists($OutputDir)) { [void][System.IO.Directory]::CreateDirectory($OutputDir) }
    if (-not (Test-NoReparseInPath ([System.IO.Path]::GetPathRoot($OutputDir)) $OutputDir)) { throw ('A pasta de saida passa por um link/juncao (recusado): ' + $OutputDir) }

    $binExt = @('.zip', '.mcpack', '.mcaddon', '.mcworld', '.mctemplate', '.exe', '.dll', '.png', '.jpg', '.jpeg', '.tga', '.ogg', '.fsb', '.wav', '.mp3', '.psd', '.7z', '.rar')
    $all = @(Get-ProjectFileList -Root $ProjectRoot -ExtraDirExclude @('.git', 'dist'))
    $sel = @()
    $skipped = @()
    foreach ($f in $all) {
        if ($Only.Count -gt 0) {
            $match = $false
            foreach ($p in $Only) { if ($f.RelPath -like $p) { $match = $true; break } }
            if (-not $match) { continue }
        }
        $ext = [System.IO.Path]::GetExtension($f.FullName).ToLowerInvariant()
        if ((-not $IncludeBinaries) -and ($binExt -contains $ext)) { $skipped += ($f.RelPath + ' (binario)'); continue }
        if ($f.Length -gt ($MaxFileKB * 1024)) { $skipped += ($f.RelPath + ' (maior que ' + $MaxFileKB + ' KB)'); continue }
        $sel += $f
    }
    if ($sel.Count -eq 0) { throw 'Nenhum arquivo selecionado para o pacote.' }

    # ---- HANDOFF_INFO.md ----
    $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')
    $L = New-Object System.Collections.ArrayList
    [void]$L.Add('# HANDOFF - Avalon Bedrock Optimizer')
    [void]$L.Add('')
    [void]$L.Add('- Gerado em: ' + $now)
    [void]$L.Add('- Versao do projeto: ' + (Get-AvalonVersion $ProjectRoot))
    if ($Note) { [void]$L.Add('- Nota: ' + $Note) }
    if ($Only.Count -gt 0) { [void]$L.Add('- Pacote PARCIAL (filtro -Only): ' + ($Only -join ', ')) } else { [void]$L.Add('- Pacote completo (exceto binarios/grandes/.git).') }
    [void]$L.Add('')
    [void]$L.Add('## Como retomar (para o Claude em uma nova conversa)')
    [void]$L.Add('1. Leia docs/PROJECT_STATE.md (estado, proxima acao), depois docs/TASKS.md e docs/DECISIONS.md.')
    [void]$L.Add('2. Consulte docs/ARCHITECTURE.md e apenas os arquivos relevantes a tarefa; nao reanalise o projeto inteiro.')
    [void]$L.Add('3. Nao repita tentativas ja registradas como falhas/rejeitadas sem nova evidencia.')
    [void]$L.Add('4. Entregue atualizacoes como ZIP no formato de scripts/Apply-Update.ps1 (ver docs/ARCHITECTURE.md).')
    [void]$L.Add('')
    [void]$L.Add('## Git')
    if ((Test-GitAvailable) -and (Test-GitRepo $ProjectRoot)) {
        $b1 = Invoke-Git $ProjectRoot @('rev-parse', '--abbrev-ref', 'HEAD')
        $lg = Invoke-Git $ProjectRoot @('log', '-8', '--format=%h %ad %s', '--date=short')
        $st = Invoke-Git $ProjectRoot @('status', '--short')
        if ($b1.ExitCode -eq 0 -and $b1.Output.Count -gt 0) { [void]$L.Add('- Ramo: ' + $b1.Output[0]) }
        [void]$L.Add('- Ultimos commits:')
        if ($lg.ExitCode -eq 0 -and $lg.Output.Count -gt 0) { foreach ($x in $lg.Output) { [void]$L.Add('  - ' + $x) } } else { [void]$L.Add('  - (nenhum commit)') }
        [void]$L.Add('- Alteracoes pendentes de integracao (git status --short):')
        $pend = @()
        if ($st.ExitCode -eq 0) { $pend = @($st.Output | Where-Object { $_.Trim().Length -gt 0 }) }
        if ($pend.Count -gt 0) { foreach ($x in $pend) { [void]$L.Add('  - ' + $x) } } else { [void]$L.Add('  - (nenhuma)') }
    }
    else { [void]$L.Add('- Git indisponivel ou repositorio nao inicializado.') }
    [void]$L.Add('')
    [void]$L.Add('## Transacoes de atualizacao incompletas')
    $pendTx = @(Get-IncompleteTransactions $br)
    if ($pendTx.Count -gt 0) {
        foreach ($t in $pendTx) { [void]$L.Add('- ' + $t.Id + ' (estado: ' + $t.Status + ') -> rode .\scripts\Apply-Update.ps1 -Recover ANTES de qualquer outra coisa') }
    }
    else { [void]$L.Add('- (nenhuma)') }
    [void]$L.Add('')
    [void]$L.Add('## Ultimos checkpoints e backups (da pasta de backups)')
    foreach ($logName in @('checkpoints.csv', 'backups.csv', 'updates.csv')) {
        $lp = Join-Path $br $logName
        if (Test-Path -LiteralPath $lp) {
            [void]$L.Add('- ' + $logName + ' (ultimas linhas):')
            foreach ($x in @(Get-Content -LiteralPath $lp -Tail 3)) { [void]$L.Add('  - ' + $x) }
        }
    }
    [void]$L.Add('')
    [void]$L.Add('## Arquivos incluidos (' + $sel.Count + ')')
    foreach ($f in $sel) { [void]$L.Add('- ' + $f.RelPath + ' (' + $f.Length + ' bytes)') }
    if ($skipped.Count -gt 0) {
        [void]$L.Add('')
        [void]$L.Add('## Arquivos NAO incluidos (' + $skipped.Count + ')')
        foreach ($x in $skipped) { [void]$L.Add('- ' + $x) }
    }
    $info = ($L -join "`n") + "`n"

    # ---- ZIP ----
    $stamp = (Get-Date).ToString('yyyyMMdd_HHmmss')
    $safe = ($Note -replace '[^A-Za-z0-9_-]', '-')
    if ($safe.Length -gt 40) { $safe = $safe.Substring(0, 40) }
    $base = 'Avalon_handoff_' + $stamp
    if ($safe) { $base = $base + '_' + $safe }
    $zipPath = Join-Path $OutputDir ($base + '.zip')
    $i = 2
    while (Test-Path -LiteralPath $zipPath) { $zipPath = Join-Path $OutputDir ('{0}_{1}.zip' -f $base, $i); $i++ }

    $hashes = New-ZipWithManifest -ZipPath $zipPath -Files $sel -ExtraText @{ 'HANDOFF_INFO.md' = $info }
    $check = Test-ZipAgainstManifest -ZipPath $zipPath -ExpectedHashes $hashes
    if (-not $check.Ok) { throw ('Pacote FALHOU na verificacao: ' + ($check.Problems -join '; ')) }
    $item = Get-Item -LiteralPath $zipPath
    $sha = Get-FileSha256 $zipPath
    [System.IO.File]::WriteAllText(($zipPath + '.sha256'), ($sha + '  ' + (Split-Path -Leaf $zipPath) + "`r`n"), [System.Text.Encoding]::ASCII)

    Write-Ok ('Pacote de continuidade criado e verificado: ' + $zipPath)
    Write-Info ('Tamanho : {0:N1} KB; arquivos: {1}' -f ($item.Length / 1KB), $check.EntryCount)
    Write-Info ('SHA-256 : ' + $sha)
    if ($skipped.Count -gt 0) { Write-Info ('{0} arquivo(s) nao incluido(s) (binarios/grandes); veja HANDOFF_INFO.md.' -f $skipped.Count) }
    Write-Info 'Envie este ZIP ao Claude na nova conversa do Projeto e peca: "Leia HANDOFF_INFO.md e docs/PROJECT_STATE.md e continue de onde parou."'
    exit 0
}
catch {
    Write-Fail $_.Exception.Message
    exit 1
}
