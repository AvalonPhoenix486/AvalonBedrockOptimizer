<#
.SYNOPSIS
  Testes REAIS da infraestrutura (Etapa 0) para Windows PowerShell 5.1.
.DESCRIPTION
  Executa os scripts do projeto (Backup, Restore, Apply-Update, Validate) em uma COPIA DESCARTAVEL do projeto,
  contra as fixtures de tests\fixtures. O projeto real NAO e alterado; a copia (e os backups dela) ficam em
  <WorkDir>\avalon_test_XXXXXXXX e sao apagados ao fim de cada caso (exclusao propria, sem recursao automatica; nao segue links).
  Cobre: links simbolicos e juncoes, destinos especiais de restauracao, ZIPs com entradas duplicadas / colisoes,
  manifestos duplicados / enormes / invalidos, queda abrupta durante a aplicacao e durante a recuperacao, falha no meio
  da restauracao, falha durante o rollback, DryRun sem residuos, rollback a partir do backup, atualizacoes que tentam
  trocar scripts protegidos, e (C22-C32) recuperacao INDEPENDENTE de atualizacoes de infraestrutura interrompidas
  (snapshot scripts_old, Common.ps1/Apply-Update.ps1 trocados por temporario, scripts truncados, fallback manual).
  Casos que dependem de link simbolico exigem Administrador ou Modo de Desenvolvedor; sem isso aparecem como SKIP
  (nao como aprovados). Juncoes nao exigem privilegio.
  Duracao tipica: alguns minutos (cada chamada abre um novo PowerShell).
  Codigo de saida: 0 = nenhuma FALHA (SKIP permitido); 1 = ha FALHAS.
.PARAMETER Only
  Executa somente os casos cujo id casa com algum padrao (ex.: 'C1*','C19-*').
.PARAMETER WriteReport
  Acrescenta esta execucao a reports\TEST_RESULTS.json do projeto (categoria automated_test, executed_on windows).
.PARAMETER WorkDir
  Pasta de trabalho (padrao: pasta TEMP). Nao pode ficar dentro do projeto e nao deve passar por links.
.EXAMPLE
  .\tests\Test-Infrastructure.ps1
.EXAMPLE
  .\tests\Test-Infrastructure.ps1 -Only 'C19-*' -KeepWorkDir
#>
[CmdletBinding()]
param(
    [string]$WorkDir = '',
    [string[]]$Only = @(),
    [switch]$KeepWorkDir,
    [switch]$WriteReport
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\scripts\Common.ps1')

if ($PSVersionTable.PSVersion.Major -lt 5) { Write-Fail 'Requer Windows PowerShell 5.1 ou superior.'; exit 1 }

$script:Src = (Resolve-FullPath (Split-Path -Parent $PSScriptRoot)).TrimEnd('\')
$script:Fix = Join-Path $script:Src 'tests\fixtures'
if (-not $WorkDir) { $WorkDir = [System.IO.Path]::GetTempPath() }
$script:Work = (Resolve-FullPath $WorkDir).TrimEnd('\')
if (Test-PathInside $script:Work $script:Src) { Write-Fail 'WorkDir nao pode ficar dentro do projeto.'; exit 1 }
if (-not [System.IO.Directory]::Exists($script:Work)) { [void][System.IO.Directory]::CreateDirectory($script:Work) }
$script:Keep = [bool]$KeepWorkDir
$script:Results = New-Object System.Collections.ArrayList
$script:Sb = $null
$script:OldBk = $env:AVALON_BACKUP_ROOT
$script:OldFault = $env:AVALON_FAULT

# ---------------------------------------------------------------------
# Infraestrutura do teste
# ---------------------------------------------------------------------
function Assert-That {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw ('ASSERT: ' + $Message) }
}

function Skip-Case {
    param([string]$Why)
    throw ('SKIP: ' + $Why)
}

function Test-CaseSelected {
    param([string]$Id)
    if ($Only.Count -eq 0) { return $true }
    foreach ($p in $Only) { if ($Id -like $p) { return $true } }
    return $false
}

function New-Sandbox {
    $root = Join-Path $script:Work ('avalon_test_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $proj = Join-Path $root 'proj'
    $sb = [pscustomobject]@{
        Root = $root
        Proj = $proj
        Bk   = (Join-Path $root 'bk')
        Out  = (Join-Path $root 'out')
        Ext  = (Join-Path $root 'ext')
        Upd  = (Join-Path $root 'upd')
    }
    foreach ($d in @($sb.Root, $sb.Proj, $sb.Bk, $sb.Out, $sb.Ext, $sb.Upd)) { [void][System.IO.Directory]::CreateDirectory($d) }
    [System.IO.File]::WriteAllText((Join-Path $sb.Ext 'canary.txt'), 'arquivo FORA do projeto: nunca deve ser lido, copiado ou alterado')
    foreach ($f in @(Get-ProjectFileList -Root $script:Src -ExtraDirExclude @('.git'))) {
        $dst = Join-Path $proj ($f.RelPath.Replace('/', '\'))
        $dir = Split-Path -Parent $dst
        if (-not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
        [System.IO.File]::Copy($f.FullName, $dst, $false)
    }
    return $sb
}

function Remove-Sandbox {
    param($Sb)
    if ($script:Keep) { Write-Info ('Mantido (-KeepWorkDir): ' + $Sb.Root); return }
    $ok = $false
    try { $ok = Remove-OwnedTree $Sb.Root $script:Work 'avalon_test_*' } catch { $ok = $false }
    if (-not $ok) { Write-Warn ('Nao foi possivel limpar totalmente ' + $Sb.Root + ' (pode apagar manualmente; nao e o projeto).') }
}

function Invoke-Tool {
    # Executa scripts\<Script> da COPIA em um novo PowerShell. -Fault define AVALON_FAULT so para esta chamada.
    param($Sb, [string]$Script, [string[]]$ToolArgs = @(), [string]$Fault = '', [string]$FullPath = '')
    $exe = Get-PowerShellExe
    $path = Join-Path $Sb.Proj ('scripts\' + $Script)
    if ($FullPath) { $path = $FullPath }
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $path) + @($ToolArgs)
    $env:AVALON_BACKUP_ROOT = $Sb.Bk
    if ($Fault) { $env:AVALON_FAULT = $Fault } else { Remove-Item Env:\AVALON_FAULT -ErrorAction SilentlyContinue }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = ''
    $code = -1
    try {
        $out = (& $exe @all 2>&1 | Out-String)
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $old
        Remove-Item Env:\AVALON_FAULT -ErrorAction SilentlyContinue
    }
    return [pscustomobject]@{ Code = $code; Out = $out }
}

function Get-Tree {
    # Mapa caminho-relativo -> SHA-256 de todos os arquivos (links nao sao seguidos).
    param([string]$Root)
    $h = @{}
    foreach ($f in @(Get-ProjectFileList -Root $Root)) { $h[$f.RelPath] = Get-FileSha256 $f.FullName }
    return $h
}

function Compare-Tree {
    param($Before, $After)
    $d = @()
    foreach ($k in $Before.Keys) {
        if (-not $After.ContainsKey($k)) { $d += ('removido: ' + $k) }
        elseif ($Before[$k] -ne $After[$k]) { $d += ('alterado: ' + $k) }
    }
    foreach ($k in $After.Keys) { if (-not $Before.ContainsKey($k)) { $d += ('novo: ' + $k) } }
    # A virgula impede o PowerShell de desenrolar arrays vazios ou unitarios no pipeline.
    return ,$d
}

function Get-TxInfo {
    param($Sb)
    $r = @()
    $root = Join-Path $Sb.Bk 'transactions'
    if ([System.IO.Directory]::Exists($root)) {
        foreach ($d in [System.IO.Directory]::GetDirectories($root)) {
            $st = Read-JsonFile (Join-Path $d 'state.json')
            $s = 'sem-estado'
            if ($null -ne $st) { $s = [string]$st.status }
            $r += [pscustomobject]@{ Id = [System.IO.Path]::GetFileName($d); Status = $s; Dir = $d }
        }
    }
    return @($r)
}

function Get-PreUpdateBackups {
    param($Sb)
    return @(Get-ChildItem -LiteralPath $Sb.Bk -Filter 'Avalon_*_pre-update*.zip' -File -ErrorAction SilentlyContinue)
}

function Get-StagingResidue {
    param($Sb)
    $stg = Join-Path $Sb.Bk 'staging'
    if (-not [System.IO.Directory]::Exists($stg)) { return @() }
    return @([System.IO.Directory]::GetFileSystemEntries($stg))
}

function Get-FixturePath {
    param([string]$Name)
    $p = Join-Path $script:Fix $Name
    if (-not [System.IO.File]::Exists($p)) { throw ('Fixture ausente (rode: python tests\make_fixtures.py): ' + $Name) }
    return $p
}

function Invoke-Apply {
    # Atualizacao a partir de uma fixture, com o SHA-256 informado "pelo chat" (aqui, calculado do proprio arquivo).
    param($Sb, [string]$Fixture, [string[]]$Extra = @(), [string]$Fault = '')
    $zip = Get-FixturePath $Fixture
    $a = @('-UpdateZip', $zip, '-ExpectedSha256', (Get-FileSha256 $zip)) + @($Extra)
    return (Invoke-Tool $Sb 'Apply-Update.ps1' $a $Fault)
}

function New-Junction {
    param([string]$Link, [string]$Target)
    [void][System.IO.Directory]::CreateDirectory($Target)
    $o = & cmd.exe /c mklink /J $Link $Target 2>&1
    if (-not (Test-IsReparse $Link)) { throw ('Nao foi possivel criar a juncao: ' + (@($o) -join ' ')) }
}

function New-Symlink {
    param([string]$Link, [string]$Target)
    try { [void](New-Item -ItemType SymbolicLink -Path $Link -Target $Target -ErrorAction Stop) }
    catch { Skip-Case 'sem privilegio para criar link simbolico (rode como Administrador ou ative o Modo de Desenvolvedor)' }
}

function New-TestUpdateZip {
    # ZIP de atualizacao criado pelo proprio teste (kind normal por padrao): Entries = hashtable caminho -> texto.
    param([string]$Path, [hashtable]$Entries, [string]$Kind = 'normal')
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        $files = @()
        foreach ($k in $Entries.Keys) {
            $bytes = $utf8.GetBytes([string]$Entries[$k])
            $e = $zip.CreateEntry([string]$k)
            $s = $e.Open()
            try { $s.Write($bytes, 0, $bytes.Length) } finally { $s.Dispose() }
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try { $h = ConvertTo-Hex ($sha.ComputeHash($bytes)) } finally { $sha.Dispose() }
            $files += [ordered]@{ path = [string]$k; sha256 = $h }
        }
        $m = [ordered]@{
            schema_version   = 1
            update_id        = 'teste-gerado'
            kind             = $Kind
            description      = 'gerado por Test-Infrastructure.ps1'
            requires_version = (Get-AvalonVersion $script:Src)
            files            = $files
        }
        $mb = $utf8.GetBytes((ConvertTo-Json -InputObject $m -Depth 5))
        $me = $zip.CreateEntry('UPDATE_MANIFEST.json')
        $ms = $me.Open()
        try { $ms.Write($mb, 0, $mb.Length) } finally { $ms.Dispose() }
    }
    finally { $zip.Dispose() }
}

function Get-ZipNames {
    param([string]$Path)
    $z = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try { return @($z.Entries | ForEach-Object { $_.FullName }) }
    finally { $z.Dispose() }
}

function Invoke-Case {
    param([string]$Id, [string]$Title, [scriptblock]$Body)
    if (-not (Test-CaseSelected $Id)) { return }
    $status = 'PASS'
    $msg = ''
    $script:Sb = $null
    try {
        $script:Sb = New-Sandbox
        & $Body
    }
    catch {
        $m = $_.Exception.Message
        if ($m.StartsWith('SKIP: ')) { $status = 'SKIP'; $msg = $m.Substring(6) }
        else { $status = 'FAIL'; $msg = ('{0} [linha {1}]' -f $m, $_.InvocationInfo.ScriptLineNumber) }
    }
    finally {
        if ($null -ne $script:Sb) { Remove-Sandbox $script:Sb }
        $script:Sb = $null
    }
    [void]$script:Results.Add([pscustomobject]@{ id = $Id; status = $status; message = ($Title + $(if ($msg) { ' -> ' + $msg } else { '' })) })
    $color = 'Green'
    if ($status -eq 'FAIL') { $color = 'Red' } elseif ($status -eq 'SKIP') { $color = 'Yellow' }
    Write-Host ('[{0}] {1} - {2}' -f $status, $Id, $Title) -ForegroundColor $color
    if ($msg) { Write-Host ('       ' + $msg) -ForegroundColor $color }
}

# ---------------------------------------------------------------------
# Casos: base
# ---------------------------------------------------------------------
Write-Host ('=== Test-Infrastructure: ' + $script:Src + ' ===')
Write-Host ('Pasta de trabalho: ' + $script:Work)

Invoke-Case 'C01-validate' 'Validate.ps1 passa na copia do projeto' {
    $r = Invoke-Tool $script:Sb 'Validate.ps1'
    Assert-That ($r.Code -eq 0) ('Validate falhou: ' + $r.Out)
}

Invoke-Case 'C02-backup-restore' 'Backup gera ZIP + .sha256 e Restore reproduz a arvore identica' {
    $sb = $script:Sb
    $before = Get-Tree $sb.Proj
    $r = Invoke-Tool $sb 'Backup.ps1' @('-Label', 'teste')
    Assert-That ($r.Code -eq 0) ('Backup falhou: ' + $r.Out)
    $zips = @(Get-ChildItem -LiteralPath $sb.Bk -Filter 'Avalon_*_teste*.zip' -File)
    Assert-That ($zips.Count -eq 1) 'esperava exatamente 1 ZIP de backup'
    $side = $zips[0].FullName + '.sha256'
    Assert-That ([System.IO.File]::Exists($side)) 'arquivo .sha256 ausente'
    Assert-That (([System.IO.File]::ReadAllText($side).Trim() -split '\s+')[0] -eq (Get-FileSha256 $zips[0].FullName)) '.sha256 nao confere com o ZIP'
    $dest = Join-Path $sb.Out 'r1'
    $r2 = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $zips[0].FullName, '-Destination', $dest)
    Assert-That ($r2.Code -eq 0) ('Restore falhou: ' + $r2.Out)
    $diff = Compare-Tree $before (Get-Tree $dest)
    Assert-That ($diff.Count -eq 0) ('arvore restaurada difere: ' + ($diff -join '; '))
    Assert-That (-not ((Get-Tree $sb.Proj).Count -ne $before.Count)) 'o projeto de origem foi alterado pelo backup'
}

# ---------------------------------------------------------------------
# Casos: links simbolicos e juncoes
# ---------------------------------------------------------------------
Invoke-Case 'C03-backup-juncao' 'Backup NAO segue juncao de pasta e registra o item ignorado' {
    $sb = $script:Sb
    New-Junction (Join-Path $sb.Proj 'src\lnk') $sb.Ext
    $r = Invoke-Tool $sb 'Backup.ps1' @('-Label', 'j')
    Assert-That ($r.Code -eq 0) ('Backup falhou: ' + $r.Out)
    $zip = @(Get-ChildItem -LiteralPath $sb.Bk -Filter 'Avalon_*_j*.zip' -File)[0].FullName
    $names = Get-ZipNames $zip
    Assert-That (-not (@($names | Where-Object { $_ -like '*canary*' -or $_ -like 'src/lnk*' }).Count)) 'o backup incluiu conteudo alcancado pela juncao'
    Assert-That ([System.IO.File]::Exists($zip + '.skipped.txt')) 'lista de ignorados (.skipped.txt) ausente'
    Assert-That (([System.IO.File]::ReadAllText($zip + '.skipped.txt')) -match 'lnk') 'a juncao nao consta em .skipped.txt'
}

Invoke-Case 'C04-backup-symlinks' 'Backup NAO segue link simbolico de arquivo nem de pasta' {
    $sb = $script:Sb
    New-Symlink (Join-Path $sb.Proj 'src\fl.txt') (Join-Path $sb.Ext 'canary.txt')
    New-Symlink (Join-Path $sb.Proj 'src\dl') $sb.Ext
    $r = Invoke-Tool $sb 'Backup.ps1' @('-Label', 's')
    Assert-That ($r.Code -eq 0) ('Backup falhou: ' + $r.Out)
    $zip = @(Get-ChildItem -LiteralPath $sb.Bk -Filter 'Avalon_*_s*.zip' -File)[0].FullName
    $names = Get-ZipNames $zip
    Assert-That (-not (@($names | Where-Object { $_ -like '*canary*' -or $_ -like 'src/fl.txt' -or $_ -like 'src/dl*' }).Count)) 'o backup incluiu um link simbolico ou seu alvo'
    $sk = [System.IO.File]::ReadAllText($zip + '.skipped.txt')
    Assert-That (($sk -match 'fl\.txt') -and ($sk -match 'dl')) 'links simbolicos nao constam em .skipped.txt'
}

Invoke-Case 'C05-raiz-projeto-link' 'Backup recusa projeto cuja raiz e juncao' {
    $sb = $script:Sb
    $lnk = Join-Path $sb.Root 'projlink'
    New-Junction $lnk $sb.Proj
    $r = Invoke-Tool $sb 'Backup.ps1' @('-ProjectRoot', $lnk)
    Assert-That ($r.Code -eq 1) ('esperava exit 1, obteve ' + $r.Code + ': ' + $r.Out)
    Assert-That (@(Get-ChildItem -LiteralPath $sb.Bk -Filter 'Avalon_*.zip' -File -ErrorAction SilentlyContinue).Count -eq 0) 'um backup foi criado apesar da raiz ser juncao'
}

Invoke-Case 'C06-pasta-backups-link' 'Backup recusa pasta de backups que e juncao' {
    $sb = $script:Sb
    $real = Join-Path $sb.Root 'bkreal'
    [void][System.IO.Directory]::CreateDirectory($real)
    $lnk = Join-Path $sb.Root 'bklink'
    New-Junction $lnk $real
    $r = Invoke-Tool $sb 'Backup.ps1' @('-BackupRoot', $lnk)
    Assert-That ($r.Code -eq 1) ('esperava exit 1, obteve ' + $r.Code + ': ' + $r.Out)
    Assert-That (@(Get-ChildItem -LiteralPath $real -Force -ErrorAction SilentlyContinue).Count -eq 0) 'algo foi gravado atras da juncao'
}

# ---------------------------------------------------------------------
# Casos: Restore
# ---------------------------------------------------------------------
Invoke-Case 'C07-restore-ok' 'Restore valido: conclui, sem sobras; destino nao vazio e recusado' {
    $sb = $script:Sb
    $zip = Get-FixturePath 'restore_ok.zip'
    $dest = Join-Path $sb.Out 'ok'
    $r = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $zip, '-Destination', $dest)
    Assert-That ($r.Code -eq 0) ('Restore falhou: ' + $r.Out)
    foreach ($f in @('README.md', 'docs\A.md', '.git\HEAD', 'src\b.txt')) { Assert-That ([System.IO.File]::Exists((Join-Path $dest $f))) ('arquivo ausente: ' + $f) }
    Assert-That (-not [System.IO.File]::Exists((Join-Path $dest '.restore-in-progress'))) 'marcador de restauracao incompleta presente em restauracao concluida'
    $names = @([System.IO.Directory]::GetFileSystemEntries($sb.Out) | ForEach-Object { [System.IO.Path]::GetFileName($_) })
    Assert-That (($names.Count -eq 1) -and ($names[0] -eq 'ok')) ('sobras em out: ' + ($names -join ', '))
    $snap = Get-Tree $dest
    $r2 = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $zip, '-Destination', $dest)
    Assert-That ($r2.Code -eq 1) 'esperava recusar destino nao vazio'
    Assert-That ((Compare-Tree $snap (Get-Tree $dest)).Count -eq 0) 'destino existente foi alterado'
}

Invoke-Case 'C08-restore-fixtures-ruins' 'Restore rejeita TODAS as fixtures restore_bad_* (duplicatas, colisoes, ../, ADS, CON, manifesto...)' {
    $sb = $script:Sb
    $bad = @()
    $n = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $script:Fix -Filter 'restore_bad_*.zip' -File | Sort-Object Name)) {
        $n++
        $dest = Join-Path $sb.Out ('b' + $n)
        $r = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $f.FullName, '-Destination', $dest)
        if ($r.Code -ne 1) { $bad += ('{0}: esperado exit 1, obteve {1}' -f $f.Name, $r.Code) }
        if (Test-Path -LiteralPath $dest) { $bad += ('{0}: destino foi criado' -f $f.Name) }
    }
    Assert-That ($n -gt 0) 'nenhuma fixture restore_bad_* encontrada'
    $left = @([System.IO.Directory]::GetFileSystemEntries($sb.Out))
    if ($left.Count -gt 0) { $bad += ('sobras em out: ' + (($left | ForEach-Object { [System.IO.Path]::GetFileName($_) }) -join ', ')) }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C09-restore-destinos-especiais' 'Restore recusa destinos especiais (CON, raiz, dispositivo, projeto, arquivo, pai inexistente, juncao)' {
    $sb = $script:Sb
    $zip = Get-FixturePath 'restore_ok.zip'
    [System.IO.File]::WriteAllText((Join-Path $sb.Out 'umarquivo.txt'), 'x')
    $j = Join-Path $sb.Out 'jd'
    $jp = Join-Path $sb.Out 'jp'
    $ext2 = Join-Path $sb.Root 'ext2'
    New-Junction $j $ext2
    New-Junction $jp $ext2
    $drive = [System.IO.Path]::GetPathRoot($sb.Out)
    $targets = @(
        (Join-Path $sb.Out 'CON'),
        (Join-Path $sb.Out 'NUL.txt'),
        $drive,
        ('\\.\' + $drive.TrimEnd('\') + '\avalon_x'),
        ('\\?\' + $drive.TrimEnd('\') + '\avalon_x'),
        (Join-Path $sb.Proj 'restaurado'),
        (Join-Path $sb.Out 'umarquivo.txt'),
        (Join-Path $sb.Out 'pai\inexistente\x'),
        $j,
        (Join-Path $jp 'filho'),
        (Join-Path $sb.Out 'a:b')
    )
    $bad = @()
    foreach ($t in $targets) {
        $r = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $zip, '-Destination', $t)
        if ($r.Code -ne 1) { $bad += ('{0}: esperado exit 1, obteve {1}' -f $t, $r.Code) }
    }
    Assert-That (@([System.IO.Directory]::GetFileSystemEntries($ext2)).Count -eq 0) 'algo foi gravado atras de uma juncao'
    Assert-That (-not (Test-Path -LiteralPath (Join-Path $sb.Proj 'restaurado'))) 'algo foi gravado dentro do projeto'
    Assert-That ((Get-Content -LiteralPath (Join-Path $sb.Out 'umarquivo.txt') -Raw) -eq 'x') 'arquivo de destino foi alterado'
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C10-restore-limites' 'Restore aplica limites de tamanho do ZIP, de entradas e de tamanho descompactado' {
    $sb = $script:Sb
    $zip = Get-FixturePath 'restore_ok.zip'
    $bad = @()
    $i = 0
    foreach ($lim in @(@('-MaxZipMB', '0'), @('-MaxEntries', '1'), @('-MaxTotalMB', '0'))) {
        $i++
        $dest = Join-Path $sb.Out ('lim' + $i)
        $r = Invoke-Tool $sb 'Restore.ps1' (@('-Backup', $zip, '-Destination', $dest) + $lim)
        if ($r.Code -ne 1) { $bad += ('{0}: esperado exit 1, obteve {1}' -f $lim[0], $r.Code) }
        if (Test-Path -LiteralPath $dest) { $bad += ('{0}: destino criado' -f $lim[0]) }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C11-restore-falha-no-meio' 'Falha no meio da restauracao nao deixa destino parcial' {
    $sb = $script:Sb
    $zip = Get-FixturePath 'restore_ok.zip'
    # (a) excecao comum: a area temporaria e limpa
    $d1 = Join-Path $sb.Out 'f1'
    $r = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $zip, '-Destination', $d1) 'restore_after_file:2:throw'
    Assert-That ($r.Code -eq 1) ('esperava exit 1, obteve ' + $r.Code)
    Assert-That (-not (Test-Path -LiteralPath $d1)) 'destino foi criado apos falha'
    Assert-That (@([System.IO.Directory]::GetFileSystemEntries($sb.Out)).Count -eq 0) 'a area temporaria nao foi limpa'
    # (b) queda abrupta: sobra SOMENTE uma pasta *.partial_* marcada como incompleta; o destino nao existe
    $d2 = Join-Path $sb.Out 'f2'
    $r = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $zip, '-Destination', $d2) 'restore_after_file:2'
    Assert-That ($r.Code -eq 99) ('esperava exit 99 (queda simulada), obteve ' + $r.Code)
    Assert-That (-not (Test-Path -LiteralPath $d2)) 'destino existe apos queda abrupta'
    $parts = @([System.IO.Directory]::GetDirectories($sb.Out) | Where-Object { $_ -like '*.partial_*' })
    Assert-That ($parts.Count -eq 1) 'esperava exatamente 1 pasta *.partial_*'
    Assert-That ([System.IO.File]::Exists((Join-Path $parts[0] '.restore-in-progress'))) 'a pasta parcial nao tem o marcador .restore-in-progress'
    # (c) nova tentativa funciona e nao se confunde com a parcial
    $r = Invoke-Tool $sb 'Restore.ps1' @('-Backup', $zip, '-Destination', $d2)
    Assert-That ($r.Code -eq 0) ('nova restauracao falhou: ' + $r.Out)
    Assert-That ([System.IO.File]::Exists((Join-Path $d2 'docs\A.md'))) 'restauracao nova incompleta'
}

# ---------------------------------------------------------------------
# Casos: Apply-Update (rejeicao, DryRun, sucesso)
# ---------------------------------------------------------------------
Invoke-Case 'C12-apply-dryrun' 'DryRun nao altera nada e nao deixa transacao nem staging residual' {
    $sb = $script:Sb
    $before = Get-Tree $sb.Proj
    $r = Invoke-Apply $sb 'update_ok.zip' @('-DryRun')
    Assert-That ($r.Code -eq 0) ('DryRun falhou: ' + $r.Out)
    Assert-That ((Compare-Tree $before (Get-Tree $sb.Proj)).Count -eq 0) 'DryRun alterou o projeto'
    Assert-That (@(Get-TxInfo $sb).Count -eq 0) 'DryRun criou transacao'
    Assert-That (@(Get-StagingResidue $sb).Count -eq 0) ('DryRun deixou staging: ' + ((Get-StagingResidue $sb) -join ', '))
    Assert-That (@(Get-PreUpdateBackups $sb).Count -eq 0) 'DryRun criou backup pre-update'
    # tambem sem alteracoes: segunda aplicacao da mesma atualizacao
    $r1 = Invoke-Apply $sb 'update_ok.zip'
    Assert-That ($r1.Code -eq 0) ('aplicacao falhou: ' + $r1.Out)
    $r2 = Invoke-Apply $sb 'update_ok.zip'
    Assert-That ($r2.Code -eq 0) 'segunda aplicacao (nada a fazer) deveria sair com 0'
    Assert-That (@(Get-StagingResidue $sb).Count -eq 0) 'fluxo "nada a fazer" deixou staging'
    Assert-That (@(Get-TxInfo $sb | Where-Object { $_.Status -ne 'committed' -and $_.Status -ne 'discarded' }).Count -eq 0) 'transacao nao terminal apos "nada a fazer"'
}

Invoke-Case 'C13-apply-ok' 'Atualizacao valida: aplica, valida, registra transacao concluida e backup pre-update' {
    $sb = $script:Sb
    $r = Invoke-Apply $sb 'update_ok.zip'
    Assert-That ($r.Code -eq 0) ('aplicacao falhou: ' + $r.Out)
    Assert-That ([System.IO.File]::Exists((Join-Path $sb.Proj 'tests\UPDATE_TEST.txt'))) 'arquivo da atualizacao ausente'
    $tx = @(Get-TxInfo $sb)
    Assert-That (($tx.Count -eq 1) -and ($tx[0].Status -eq 'committed')) 'esperava 1 transacao committed'
    Assert-That (@(Get-PreUpdateBackups $sb).Count -eq 1) 'esperava 1 backup pre-update'
    Assert-That (@(Get-StagingResidue $sb).Count -eq 0) 'staging residual'
    $v = Invoke-Tool $sb 'Validate.ps1'
    Assert-That ($v.Code -eq 0) ('Validate falhou apos a atualizacao: ' + $v.Out)
}

Invoke-Case 'C14-apply-fixtures-ruins' 'Apply rejeita TODAS as fixtures update_bad_* sem alterar o projeto (duplicatas, manifestos, ../, .git, hash...)' {
    $sb = $script:Sb
    $before = Get-Tree $sb.Proj
    $bad = @()
    $n = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $script:Fix -Filter 'update_bad_*.zip' -File | Sort-Object Name)) {
        $n++
        $extra = @()
        if ($f.Name -eq 'update_bad_infra_nonascii.zip') { $extra = @('-AllowInfrastructure') }
        $r = Invoke-Apply $sb $f.Name $extra
        if ($r.Code -ne 1) { $bad += ('{0}: esperado exit 1, obteve {1}' -f $f.Name, $r.Code) }
    }
    Assert-That ($n -gt 0) 'nenhuma fixture update_bad_* encontrada'
    $diff = Compare-Tree $before (Get-Tree $sb.Proj)
    if ($diff.Count -gt 0) { $bad += ('projeto alterado: ' + ($diff -join '; ')) }
    if (@(Get-PreUpdateBackups $sb).Count -gt 0) { $bad += 'foi criado backup pre-update para atualizacao rejeitada' }
    $open = @(Get-TxInfo $sb | Where-Object { $_.Status -ne 'discarded' -and $_.Status -ne 'committed' -and $_.Status -ne 'rolled_back' })
    if ($open.Count -gt 0) { $bad += 'ficou transacao incompleta apos rejeicao' }
    if (@(Get-StagingResidue $sb).Count -gt 0) { $bad += 'staging residual apos rejeicoes' }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C15-apply-scripts-protegidos' 'Atualizacao comum nao troca scripts centrais, Setup.cmd nem o relatorio de testes' {
    $sb = $script:Sb
    $files = @('scripts\Backup.ps1', 'scripts\Apply-Update.ps1', 'Setup.cmd', 'reports\TEST_RESULTS.json')
    $h0 = @{}
    foreach ($f in $files) { $h0[$f] = Get-FileSha256 (Join-Path $sb.Proj $f) }
    foreach ($z in @('update_bad_protected_script.zip', 'update_bad_protected_setup.zip', 'update_bad_protected_report.zip', 'update_bad_exec_in_normal.zip')) {
        $r = Invoke-Apply $sb $z
        Assert-That ($r.Code -eq 1) ($z + ': esperado exit 1, obteve ' + $r.Code)
    }
    foreach ($f in $files) { Assert-That ((Get-FileSha256 (Join-Path $sb.Proj $f)) -eq $h0[$f]) ('arquivo protegido foi alterado: ' + $f) }
    $r = Invoke-Apply $sb 'update_bad_protected_script.zip'
    Assert-That ($r.Out -match 'infraestrutura') 'a mensagem deveria explicar que scripts centrais exigem atualizacao de infraestrutura'
}

Invoke-Case 'C16-apply-infra' 'Atualizacao de infraestrutura exige -AllowInfrastructure e confere sintaxe/ASCII dos scripts' {
    $sb = $script:Sb
    $r = Invoke-Apply $sb 'update_infra_ok.zip'
    Assert-That ($r.Code -eq 1) 'sem -AllowInfrastructure deveria ser recusada'
    Assert-That (-not [System.IO.File]::Exists((Join-Path $sb.Proj 'scripts\_infra_test.ps1'))) 'script foi aplicado sem autorizacao'
    $r = Invoke-Apply $sb 'update_infra_ok.zip' @('-AllowInfrastructure')
    Assert-That ($r.Code -eq 0) ('com -AllowInfrastructure deveria aplicar: ' + $r.Out)
    Assert-That ([System.IO.File]::Exists((Join-Path $sb.Proj 'scripts\_infra_test.ps1'))) 'script da atualizacao ausente'
    $zipI = Get-FixturePath 'update_infra_ok.zip'
    $w = Invoke-Tool $sb 'Apply-Update.ps1' @('-UpdateZip', $zipI, '-AllowInfrastructure', '-ExpectedSha256', ('0' * 64))
    Assert-That (($w.Code -eq 1) -and ($w.Out -match 'difere')) ('SHA-256 errado deveria ser recusado: ' + $w.Out)
    $w2 = Invoke-Tool $sb 'Apply-Update.ps1' @('-UpdateZip', $zipI, '-AllowInfrastructure', '-DryRun')
    Assert-That (($w2.Code -eq 1) -and ($w2.Out -match 'ExpectedSha256')) ('infraestrutura sem -ExpectedSha256 completo deveria ser recusada: ' + $w2.Out)
}

Invoke-Case 'C17-apply-juncao-destino' 'Atualizacao que escreveria atraves de uma juncao e recusada e nada vaza para fora do projeto' {
    $sb = $script:Sb
    New-Junction (Join-Path $sb.Proj 'src\lnk') $sb.Ext
    $zip = Join-Path $sb.Upd 'via_juncao.zip'
    New-TestUpdateZip $zip @{ 'src/lnk/x.txt' = 'nao deve aparecer fora do projeto' }
    $before = Get-Tree $sb.Proj
    $a = @('-UpdateZip', $zip, '-ExpectedSha256', (Get-FileSha256 $zip))
    $r = Invoke-Tool $sb 'Apply-Update.ps1' $a
    Assert-That ($r.Code -eq 1) ('esperado exit 1, obteve ' + $r.Code + ': ' + $r.Out)
    Assert-That (-not [System.IO.File]::Exists((Join-Path $sb.Ext 'x.txt'))) 'um arquivo foi gravado atras da juncao'
    Assert-That (@(Get-PreUpdateBackups $sb).Count -eq 0) 'criou backup para atualizacao recusada'
    Assert-That ((Compare-Tree $before (Get-Tree $sb.Proj)).Count -eq 0) 'projeto alterado'
}

# ---------------------------------------------------------------------
# Casos: transacao, queda, rollback e recuperacao
# ---------------------------------------------------------------------
Invoke-Case 'C18-apply-validacao-falha-rollback' 'Validacao falha apos aplicar: rollback automatico restaura o estado anterior' {
    $sb = $script:Sb
    $before = Get-Tree $sb.Proj
    $r = Invoke-Apply $sb 'update_breaks_validate.zip'
    Assert-That ($r.Code -eq 2) ('esperado exit 2, obteve ' + $r.Code + ': ' + $r.Out)
    Assert-That ((Compare-Tree $before (Get-Tree $sb.Proj)).Count -eq 0) 'o projeto nao voltou ao estado anterior'
    $tx = @(Get-TxInfo $sb)
    Assert-That (($tx.Count -eq 1) -and ($tx[0].Status -eq 'rolled_back')) 'esperava 1 transacao rolled_back'
    Assert-That (@(Get-PreUpdateBackups $sb).Count -eq 1) 'backup pre-update deveria ser preservado'
    $v = Invoke-Tool $sb 'Validate.ps1'
    Assert-That ($v.Code -eq 0) ('Validate falhou apos o rollback: ' + $v.Out)
}

Invoke-Case 'C19-queda-e-recuperacao' 'Queda ABRUPTA em cada fase da aplicacao: Validate/Apply recusam, -Recover restaura, nova aplicacao funciona' {
    $bad = @()
    foreach ($fault in @('apply_after_ready:1', 'apply_after_begin:1', 'apply_after_file:1', 'apply_after_file:2', 'apply_before_validate:1')) {
        $sb = New-Sandbox
        try {
            $before = Get-Tree $sb.Proj
            $r = Invoke-Apply $sb 'update_ok_multi.zip' @() $fault
            if ($r.Code -ne 99) { $bad += ('{0}: esperado exit 99 (queda), obteve {1}' -f $fault, $r.Code); continue }
            $v = Invoke-Tool $sb 'Validate.ps1'
            if (($v.Code -ne 1) -or ($v.Out -notmatch 'transacao\.pendente')) { $bad += ('{0}: Validate deveria falhar por transacao pendente' -f $fault) }
            $r2 = Invoke-Apply $sb 'update_ok.zip'
            if (($r2.Code -ne 1) -or ($r2.Out -notmatch 'Recover')) { $bad += ('{0}: nova atualizacao deveria ser recusada ate -Recover' -f $fault) }
            $rec = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover')
            if ($rec.Code -ne 0) { $bad += ('{0}: -Recover falhou (exit {1}): {2}' -f $fault, $rec.Code, $rec.Out); continue }
            $diff = Compare-Tree $before (Get-Tree $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0}: estado nao restaurado: {1}' -f $fault, ($diff -join '; ')) }
            if (Test-Path -LiteralPath (Join-Path $sb.Proj 'src\novo')) { $bad += ('{0}: pasta criada pela atualizacao nao foi removida' -f $fault) }
            $v2 = Invoke-Tool $sb 'Validate.ps1'
            if ($v2.Code -ne 0) { $bad += ('{0}: Validate falhou apos -Recover: {1}' -f $fault, $v2.Out) }
            $ok = Invoke-Apply $sb 'update_ok_multi.zip'
            if ($ok.Code -ne 0) { $bad += ('{0}: nova aplicacao apos recuperar falhou (exit {1})' -f $fault, $ok.Code) }
        }
        finally { Remove-Sandbox $sb }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C20-recuperacao-via-backup' 'Rollback ausente ou corrompido: -Recover usa o backup pre-update' {
    $bad = @()
    foreach ($mode in @('apagar', 'corromper')) {
        $sb = New-Sandbox
        try {
            $before = Get-Tree $sb.Proj
            $r = Invoke-Apply $sb 'update_ok_multi.zip' @() 'apply_after_file:1'
            if ($r.Code -ne 99) { $bad += ('{0}: esperado exit 99, obteve {1}' -f $mode, $r.Code); continue }
            $tx = @(Get-TxInfo $sb)
            $rb = Join-Path $tx[0].Dir 'rollback\docs\TASKS.md'
            if (-not [System.IO.File]::Exists($rb)) { $bad += ('{0}: copia de rollback esperada nao existe: {1}' -f $mode, $rb); continue }
            if ($mode -eq 'apagar') { [System.IO.File]::Delete($rb) } else { [System.IO.File]::WriteAllText($rb, 'conteudo corrompido') }
            $rec = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover')
            if ($rec.Code -ne 0) { $bad += ('{0}: -Recover falhou (exit {1}): {2}' -f $mode, $rec.Code, $rec.Out); continue }
            $diff = Compare-Tree $before (Get-Tree $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0}: estado nao restaurado: {1}' -f $mode, ($diff -join '; ')) }
        }
        finally { Remove-Sandbox $sb }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C21-falha-no-rollback' 'Falha DURANTE o rollback preserva a transacao (exit 3) e -Recover conclui; queda durante -Recover tambem' {
    $sb = $script:Sb
    $before = Get-Tree $sb.Proj
    $r = Invoke-Apply $sb 'update_breaks_validate.zip' @() 'rollback_file:1:throw'
    Assert-That ($r.Code -eq 3) ('esperado exit 3 (rollback incompleto), obteve ' + $r.Code + ': ' + $r.Out)
    $tx = @(Get-TxInfo $sb)
    Assert-That (($tx.Count -eq 1) -and ($tx[0].Status -eq 'rollback_failed')) 'esperava 1 transacao rollback_failed (preservada)'
    Assert-That ((Compare-Tree $before (Get-Tree $sb.Proj)).Count -gt 0) 'o teste nao provocou rollback incompleto (nada ficou pendente)'
    $v = Invoke-Tool $sb 'Validate.ps1'
    Assert-That ($v.Code -eq 1) 'Validate deveria falhar com transacao pendente'
    $rec = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover')
    Assert-That ($rec.Code -eq 0) ('-Recover falhou: ' + $rec.Out)
    Assert-That ((Compare-Tree $before (Get-Tree $sb.Proj)).Count -eq 0) 'estado nao restaurado por -Recover'
    # queda durante a propria recuperacao: repetir -Recover deve concluir (idempotente)
    $sb2 = New-Sandbox
    try {
        $b2 = Get-Tree $sb2.Proj
        $x = Invoke-Apply $sb2 'update_ok_multi.zip' @() 'apply_before_validate:1'
        Assert-That ($x.Code -eq 99) ('esperado exit 99, obteve ' + $x.Code)
        $c1 = Invoke-Tool $sb2 'Apply-Update.ps1' @('-Recover') 'rollback_after_file:1'
        Assert-That ($c1.Code -eq 99) ('esperado exit 99 (queda na recuperacao), obteve ' + $c1.Code)
        $c2 = Invoke-Tool $sb2 'Apply-Update.ps1' @('-Recover')
        Assert-That ($c2.Code -eq 0) ('segunda recuperacao falhou: ' + $c2.Out)
        Assert-That ((Compare-Tree $b2 (Get-Tree $sb2.Proj)).Count -eq 0) 'estado nao restaurado apos recuperacao interrompida'
    }
    finally { Remove-Sandbox $sb2 }
}

# ---------------------------------------------------------------------
# Casos: recuperacao INDEPENDENTE de atualizacao de infraestrutura (v0.1.2, achado 1 da auditoria complementar)
# ---------------------------------------------------------------------
function New-InfraTestZip {
    # ZIP kind=infrastructure gerado a partir dos scripts da PROPRIA copia de teste: um script novo, e os scripts de
    # $Scripts com uma linha de comentario a mais (continuam validos). $Extra: caminho -> texto (acrescenta/substitui).
    param($Sb, [string]$Name, [string[]]$Scripts = @('Common.ps1', 'Apply-Update.ps1'), [hashtable]$Extra = @{})
    $ent = @{}
    $ent['scripts/_infra_test.ps1'] = "# script novo de teste`r`n"
    foreach ($s in $Scripts) {
        $ent['scripts/' + $s] = ([System.IO.File]::ReadAllText((Join-Path $Sb.Proj ('scripts\' + $s))) + "`r`n# avalon-test-marker`r`n")
    }
    foreach ($k in $Extra.Keys) { $ent[[string]$k] = [string]$Extra[$k] }
    $p = Join-Path $Sb.Upd ($Name + '.zip')
    New-TestUpdateZip $p $ent 'infrastructure'
    return $p
}

function Invoke-ApplyInfra {
    param($Sb, [string]$Zip, [string]$Fault = '')
    $a = @('-UpdateZip', $Zip, '-ExpectedSha256', (Get-FileSha256 $Zip), '-AllowInfrastructure')
    return (Invoke-Tool $Sb 'Apply-Update.ps1' $a $Fault)
}

function Invoke-RecoverFromOld {
    # Recuperacao direto do snapshot da transacao (comando manual da documentacao).
    param($Sb, [string]$TxDir, [string]$Fault = '')
    $args2 = @('-Recover', '-ProjectRoot', $Sb.Proj, '-BackupRoot', $Sb.Bk)
    return (Invoke-Tool $Sb 'Apply-Update.ps1' $args2 $Fault (Join-Path $TxDir 'scripts_old\Apply-Update.ps1'))
}

function Add-UserData {
    # Dados do usuario que NENHUMA operacao pode alterar: arquivo em src\ e um script proprio dentro de scripts\.
    param($Sb)
    [System.IO.File]::WriteAllText((Join-Path $Sb.Proj 'src\dados_usuario.txt'), 'dado do usuario: nunca deve mudar')
    [System.IO.File]::WriteAllText((Join-Path $Sb.Proj 'scripts\_meu_script_usuario.ps1'), '# script do usuario (nao faz parte da atualizacao)')
}

function Get-TreeCore {
    # Get-Tree sem as copias <arquivo>.bak_<id> (preservadas de proposito apos queda; verificadas a parte).
    param([string]$Root)
    $t = Get-Tree $Root
    $o = @{}
    # tambem ignora as pastas do fallback seguro (scripts.evidencia_*, scripts.restore_*), preservadas de proposito
    foreach ($k in $t.Keys) { if (($k -notmatch '\.bak_[0-9a-f]{8}$') -and ($k -notmatch '^scripts\.(evidencia|restore)_')) { $o[$k] = $t[$k] } }
    return $o
}

function Get-LeftoverFiles {
    param([string]$Root, [string]$Filter)
    return @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force -Filter $Filter -ErrorAction SilentlyContinue)
}

function Get-JournalBegins {
    param([string]$TxDir)
    $r = @()
    foreach ($l in @(Read-JournalLines (Join-Path $TxDir 'journal.log'))) {
        $f = $l.Split("`t")
        if (($f.Count -ge 2) -and ($f[0] -eq 'BEGIN')) { $r += $f[1] }
    }
    return @($r)
}

function Test-FileHasMarker {
    param([string]$Path)
    return ([System.IO.File]::ReadAllText($Path).Contains('avalon-test-marker'))
}

Invoke-Case 'C22-infra-snapshot-ok' 'Infra: snapshot completo de scripts\ (scripts_old) verificado antes do 1o BEGIN, ordem segura e recuperador utilizavel' {
    $sb = $script:Sb
    Add-UserData $sb
    $scriptsBefore = Get-Tree (Join-Path $sb.Proj 'scripts')
    $zip = New-InfraTestZip $sb 'infra_a'
    $r = Invoke-ApplyInfra $sb $zip
    Assert-That ($r.Code -eq 0) ('atualizacao de infraestrutura deveria aplicar: ' + $r.Out)
    Assert-That (Test-FileHasMarker (Join-Path $sb.Proj 'scripts\Common.ps1')) 'Common.ps1 nao foi atualizado'
    Assert-That (Test-FileHasMarker (Join-Path $sb.Proj 'scripts\Apply-Update.ps1')) 'Apply-Update.ps1 nao foi atualizado'
    $tx = @(Get-TxInfo $sb)
    Assert-That (($tx.Count -eq 1) -and ($tx[0].Status -eq 'committed')) 'esperava 1 transacao committed'
    $txDir = $tx[0].Dir
    $old = Join-Path $txDir 'scripts_old'
    Assert-That ([System.IO.Directory]::Exists($old)) 'scripts_old ausente na transacao'
    Assert-That ((Compare-Tree $scriptsBefore (Get-Tree $old)).Count -eq 0) 'scripts_old nao e copia identica de scripts\ anterior'
    $plan = Read-JsonFile (Join-Path $txDir 'plan.json')
    Assert-That (@($plan.scripts_snapshot).Count -eq $scriptsBefore.Count) 'plan.json nao registra todos os arquivos do snapshot'
    foreach ($e in @($plan.scripts_snapshot)) { Assert-That ($scriptsBefore[[string]$e.rel] -eq [string]$e.sha256) ('hash do plano difere do original: ' + $e.rel) }
    $sums = [System.IO.File]::ReadAllLines((Join-Path $txDir 'scripts_old.sha256'))
    Assert-That ($sums.Count -eq $scriptsBefore.Count) 'scripts_old.sha256 incompleto'
    foreach ($s in $sums) {
        Assert-That ($s -match '^([0-9a-f]{64}) \*(.+)$') ('linha invalida em scripts_old.sha256: ' + $s)
        Assert-That ($scriptsBefore[$Matches[2]] -eq $Matches[1]) ('hash errado em scripts_old.sha256: ' + $Matches[2])
    }
    $st = Read-JsonFile (Join-Path $txDir 'state.json')
    Assert-That ([string]$st.scripts_snapshot -eq 'verified') 'state.json deveria registrar scripts_snapshot=verified'
    $begins = @(Get-JournalBegins $txDir)
    Assert-That (($begins.Count -eq 3) -and ($begins[1] -eq 'scripts/Common.ps1') -and ($begins[2] -eq 'scripts/Apply-Update.ps1')) ('ordem de aplicacao insegura: ' + ($begins -join ', '))
    $rec = Invoke-RecoverFromOld $sb $txDir
    Assert-That (($rec.Code -eq 0) -and ($rec.Out -match 'Nenhuma transacao incompleta')) ('o recuperador de scripts_old deveria iniciar e concluir: ' + $rec.Out)
    $noRoot = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover') '' (Join-Path $old 'Apply-Update.ps1')
    Assert-That (($noRoot.Code -eq 1) -and ($noRoot.Out -match 'ProjectRoot')) ('scripts_old sem -ProjectRoot deveria ser recusado: ' + $noRoot.Out)
    $noApply = Invoke-Tool $sb 'Apply-Update.ps1' @('-UpdateZip', (Get-FixturePath 'update_ok.zip'), '-ProjectRoot', $sb.Proj, '-BackupRoot', $sb.Bk) '' (Join-Path $old 'Apply-Update.ps1')
    Assert-That ($noApply.Code -eq 1) 'scripts_old so pode ser usado com -Recover'
    $v = Invoke-Tool $sb 'Validate.ps1'
    Assert-That ($v.Code -eq 0) ('Validate falhou apos a atualizacao de infraestrutura: ' + $v.Out)
}

Invoke-Case 'C23-infra-queda-recuperacao-scripts-old' 'Infra: queda (exit) ou erro (throw) em cada fase -> recuperacao por scripts_old\ restaura a arvore; dados, backups e evidencias preservados' {
    $bad = @()
    $exitCases = @(
        @{ f = 'apply_after_file:1'; why = 'apos a 1a substituicao' },
        @{ f = 'replace_after_tmp:2'; why = 'durante a troca de Common.ps1 (temporario gravado, nada trocado)' },
        @{ f = 'replace_after_swap:2'; why = 'durante a troca de Common.ps1 (trocado, .bak ainda nao apagado)' },
        @{ f = 'apply_after_file:2'; why = 'Common.ps1 trocado, Apply-Update.ps1 nao' },
        @{ f = 'replace_after_tmp:3'; why = 'durante a troca de Apply-Update.ps1' },
        @{ f = 'apply_before_validate:1'; why = 'tudo trocado, antes da validacao' }
    )
    foreach ($c in $exitCases) {
        $fault = $c.f + ':exit'
        $sb = New-Sandbox
        try {
            Add-UserData $sb
            $canary = Get-FileSha256 (Join-Path $sb.Ext 'canary.txt')
            $before = Get-Tree $sb.Proj
            $zip = New-InfraTestZip $sb 'infra_q'
            $r = Invoke-ApplyInfra $sb $zip $fault
            if ($r.Code -ne 99) { $bad += ('{0} [exit]: esperado exit 99 (queda), obteve {1}: {2}' -f $c.why, $r.Code, $r.Out); continue }
            $tx = @(Get-TxInfo $sb)
            if ($tx.Count -ne 1) { $bad += ('{0} [exit]: esperava 1 transacao' -f $c.why); continue }
            $txDir = $tx[0].Dir
            $baksBefore = @(Get-LeftoverFiles $sb.Proj '*.bak_*')
            $v = Invoke-Tool $sb 'Validate.ps1'
            if (($v.Code -ne 1) -or ($v.Out -notmatch 'transacao\.pendente')) { $bad += ('{0} [exit]: Validate deveria falhar por transacao pendente' -f $c.why) }
            $rec = Invoke-RecoverFromOld $sb $txDir
            if ($rec.Code -ne 0) { $bad += ('{0} [exit]: recuperacao por scripts_old falhou (exit {1}): {2}' -f $c.why, $rec.Code, $rec.Out); continue }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0} [exit]: arvore nao restaurada: {1}' -f $c.why, ($diff -join '; ')) }
            if (@(Get-LeftoverFiles $sb.Proj '*.avalon_tmp_*').Count -gt 0) { $bad += ('{0} [exit]: temporario da atualizacao nao foi removido' -f $c.why) }
            foreach ($b in $baksBefore) { if (-not [System.IO.File]::Exists($b.FullName)) { $bad += ('{0} [exit]: copia .bak_ foi apagada: {1}' -f $c.why, $b.Name) } }
            if ((Get-FileSha256 (Join-Path $sb.Ext 'canary.txt')) -ne $canary) { $bad += ('{0} [exit]: arquivo fora do projeto foi alterado' -f $c.why) }
            $st = Read-JsonFile (Join-Path $txDir 'state.json')
            if ([string]$st.status -ne 'rolled_back') { $bad += ('{0} [exit]: transacao deveria ficar rolled_back, esta {1}' -f $c.why, $st.status) }
            foreach ($keep in @('scripts_old', 'rollback', 'plan.json', 'journal.log', 'scripts_old.sha256')) {
                if (-not (Test-Path -LiteralPath (Join-Path $txDir $keep))) { $bad += ('{0} [exit]: evidencia apagada: {1}' -f $c.why, $keep) }
            }
            if (@(Get-PreUpdateBackups $sb).Count -ne 1) { $bad += ('{0} [exit]: backup pre-update deveria estar preservado' -f $c.why) }
            $v2 = Invoke-Tool $sb 'Validate.ps1'
            if ($v2.Code -ne 0) { $bad += ('{0} [exit]: Validate falhou apos a recuperacao: {1}' -f $c.why, $v2.Out) }
        }
        finally { Remove-Sandbox $sb }
    }
    $throwCases = @(
        @{ f = 'apply_after_file:1'; why = 'apos a 1a substituicao' },
        @{ f = 'replace_after_tmp:2'; why = 'durante a troca de Common.ps1' },
        @{ f = 'replace_after_tmp:3'; why = 'durante a troca de Apply-Update.ps1' },
        @{ f = 'apply_before_validate:1'; why = 'antes da validacao' }
    )
    foreach ($c in $throwCases) {
        $fault = $c.f + ':throw'
        $sb = New-Sandbox
        try {
            Add-UserData $sb
            $before = Get-Tree $sb.Proj
            $zip = New-InfraTestZip $sb 'infra_t'
            $r = Invoke-ApplyInfra $sb $zip $fault
            if ($r.Code -ne 2) { $bad += ('{0} [throw]: esperado exit 2 (revertido), obteve {1}: {2}' -f $c.why, $r.Code, $r.Out); continue }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0} [throw]: arvore nao restaurada: {1}' -f $c.why, ($diff -join '; ')) }
            if (@(Get-LeftoverFiles $sb.Proj '*.avalon_tmp_*').Count -gt 0) { $bad += ('{0} [throw]: temporario da atualizacao nao foi removido' -f $c.why) }
            $tx = @(Get-TxInfo $sb)
            if (($tx.Count -ne 1) -or ($tx[0].Status -ne 'rolled_back')) { $bad += ('{0} [throw]: esperava 1 transacao rolled_back' -f $c.why) }
            if (@(Get-PreUpdateBackups $sb).Count -ne 1) { $bad += ('{0} [throw]: backup pre-update deveria estar preservado' -f $c.why) }
            $v = Invoke-Tool $sb 'Validate.ps1'
            if ($v.Code -ne 0) { $bad += ('{0} [throw]: Validate falhou apos o rollback: {1}' -f $c.why, $v.Out) }
        }
        finally { Remove-Sandbox $sb }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C24-infra-script-truncado' 'Infra: Common.ps1 ou Apply-Update.ps1 TRUNCADO (scripts\ inutilizavel): so a recuperacao por scripts_old\ funciona, e a copia truncada fica preservada' {
    $bad = @()
    foreach ($c in @(@{ f = 'apply_after_begin:2:exit'; file = 'Common.ps1' }, @{ f = 'apply_after_begin:3:exit'; file = 'Apply-Update.ps1' })) {
        $sb = New-Sandbox
        try {
            Add-UserData $sb
            $before = Get-Tree $sb.Proj
            $zip = New-InfraTestZip $sb 'infra_tr'
            $r = Invoke-ApplyInfra $sb $zip $c.f
            if ($r.Code -ne 99) { $bad += ('{0}: esperado exit 99, obteve {1}: {2}' -f $c.file, $r.Code, $r.Out); continue }
            $txDir = @(Get-TxInfo $sb)[0].Dir
            # Simula o que uma copia NAO atomica interrompida deixaria: o arquivo cujo BEGIN ja esta no journal, cortado.
            $target = Join-Path $sb.Proj ('scripts\' + $c.file)
            $fs = New-Object System.IO.FileStream($target, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try { $fs.SetLength(200) } finally { $fs.Dispose() }
            $main = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover')
            if ($main.Code -eq 0) { $bad += ('{0}: -Recover por scripts\ deveria falhar com o script truncado (o cenario nao reproduziu o risco)' -f $c.file) }
            $rec = Invoke-RecoverFromOld $sb $txDir
            if ($rec.Code -ne 0) { $bad += ('{0}: recuperacao por scripts_old falhou (exit {1}): {2}' -f $c.file, $rec.Code, $rec.Out); continue }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0}: arvore nao restaurada: {1}' -f $c.file, ($diff -join '; ')) }
            $pres = Join-Path $txDir 'preserved'
            if ((-not [System.IO.Directory]::Exists($pres)) -or (@([System.IO.Directory]::GetFiles($pres)).Count -lt 1)) { $bad += ('{0}: a copia truncada deveria ficar preservada em preserved\' -f $c.file) }
            $v = Invoke-Tool $sb 'Validate.ps1'
            if ($v.Code -ne 0) { $bad += ('{0}: Validate falhou apos a recuperacao: {1}' -f $c.file, $v.Out) }
        }
        finally { Remove-Sandbox $sb }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C25-infra-snapshot-invalido' 'Infra: snapshot incompleto, divergente ou interrompido NAO permite iniciar a atualizacao (nenhum BEGIN, projeto intacto)' {
    $bad = @()
    $cases = @(
        @{ f = 'snapshot_file:1:delete'; pat = 'arquivo ausente'; why = 'arquivo do snapshot ausente (incompleto)' },
        @{ f = 'snapshot_file:2:corrupt'; pat = 'divergente \(SHA-256\)'; why = 'arquivo do snapshot com hash divergente (mesmo tamanho)' },
        @{ f = 'snapshot_file:3:truncate'; pat = 'divergente \(tamanho\)'; why = 'arquivo do snapshot truncado' },
        @{ f = 'snapshot_recheck:1:corrupt'; pat = 'rechecagem.*divergente \(SHA-256\)'; why = 'snapshot adulterado depois de gravado (rechecagem antes do 1o BEGIN)' },
        @{ f = 'snapshot_file:1:throw'; pat = 'FAULT_INJECTION'; why = 'erro ao copiar o snapshot' }
    )
    foreach ($c in $cases) {
        $sb = New-Sandbox
        try {
            Add-UserData $sb
            $before = Get-Tree $sb.Proj
            $zip = New-InfraTestZip $sb 'infra_s'
            $r = Invoke-ApplyInfra $sb $zip $c.f
            if ($r.Code -ne 1) { $bad += ('{0}: esperado exit 1 (recusada), obteve {1}: {2}' -f $c.why, $r.Code, $r.Out); continue }
            if ($r.Out -notmatch $c.pat) { $bad += ('{0}: mensagem deveria citar "{1}": {2}' -f $c.why, $c.pat, $r.Out) }
            $diff = Compare-Tree $before (Get-Tree $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0}: o projeto foi alterado: {1}' -f $c.why, ($diff -join '; ')) }
            $tx = @(Get-TxInfo $sb)
            if (($tx.Count -ne 1) -or ($tx[0].Status -ne 'discarded')) { $bad += ('{0}: esperava 1 transacao discarded' -f $c.why); continue }
            if (@(Get-JournalBegins $tx[0].Dir).Count -ne 0) { $bad += ('{0}: nao deveria haver BEGIN no journal' -f $c.why) }
            if (-not [System.IO.Directory]::Exists((Join-Path $tx[0].Dir 'scripts_old'))) { $bad += ('{0}: a evidencia scripts_old deveria ser preservada' -f $c.why) }
            $ok = Invoke-ApplyInfra $sb $zip
            if ($ok.Code -ne 0) { $bad += ('{0}: nova tentativa sem falha deveria aplicar (exit {1}): {2}' -f $c.why, $ok.Code, $ok.Out) }
        }
        finally { Remove-Sandbox $sb }
    }
    # queda (exit) no MEIO da copia do snapshot: nada do projeto foi tocado; -Recover descarta a transacao
    $sb = New-Sandbox
    try {
        $before = Get-Tree $sb.Proj
        $zip = New-InfraTestZip $sb 'infra_s2'
        $r = Invoke-ApplyInfra $sb $zip 'snapshot_after_file:2:exit'
        if ($r.Code -ne 99) { $bad += ('queda no snapshot: esperado exit 99, obteve ' + $r.Code) }
        else {
            $v = Invoke-Tool $sb 'Validate.ps1'
            if (($v.Code -ne 1) -or ($v.Out -notmatch 'transacao\.pendente')) { $bad += 'queda no snapshot: Validate deveria acusar transacao pendente' }
            $rec = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover')
            if ($rec.Code -ne 0) { $bad += ('queda no snapshot: -Recover falhou: ' + $rec.Out) }
            $diff = Compare-Tree $before (Get-Tree $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('queda no snapshot: o projeto foi alterado: ' + ($diff -join '; ')) }
            $tx = @(Get-TxInfo $sb)
            if (($tx.Count -ne 1) -or ($tx[0].Status -ne 'discarded')) { $bad += 'queda no snapshot: esperava transacao discarded' }
        }
    }
    finally { Remove-Sandbox $sb }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

function Invoke-Native {
    # Mesmo mecanismo de Invoke-Tool (ErrorActionPreference=Continue, 2>&1 | Out-String, $LASTEXITCODE), para qualquer exe.
    param([string]$Exe, [string[]]$ExeArgs = @())
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = ''
    $code = -1
    try {
        $out = (& $Exe @ExeArgs 2>&1 | Out-String)
        $code = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $old }
    return [pscustomobject]@{ Code = $code; Out = $out }
}

function Get-PrintedLines {
    # Linhas "PS-A> ..." / "PS-B> ..." exatamente como o Apply-Update as imprimiu.
    param([string]$Out, [string]$Tag)
    $r = @()
    foreach ($m in [regex]::Matches($Out, ('(?m)' + [regex]::Escape($Tag) + '> (.*?)\r?$'))) { $r += $m.Groups[1].Value }
    return @($r)
}

function Invoke-PrintedRoute {
    # Executa LITERALMENTE as linhas impressas (arquivo .ps1 temporario ASCII, novo PowerShell, mesmo Invoke-Native).
    param($Sb, [string]$Out, [string]$Tag, [int]$First = 0, [int]$Last = -1)
    $lines = @(Get-PrintedLines $Out $Tag)
    if (($Last -ge 0) -and ($lines.Count -gt $Last)) { $lines = @($lines[$First..$Last]) }
    if ($lines.Count -eq 0) { return [pscustomobject]@{ Code = -2; Out = ('nenhuma linha ' + $Tag + ' na saida'); Lines = @() } }
    $f = Join-Path $Sb.Root ('rota_' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.ps1')
    $body = "`$ErrorActionPreference = 'Stop'`r`n" + ($lines -join "`r`n") + "`r`nexit `$LASTEXITCODE`r`n"
    [System.IO.File]::WriteAllText($f, $body, (New-Object System.Text.ASCIIEncoding))
    $r = Invoke-Native (Get-PowerShellExe) @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $f)
    return [pscustomobject]@{ Code = $r.Code; Out = $r.Out; Lines = $lines }
}

function Set-FileLen {
    param([string]$Path, [int]$Len = 200)
    $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try { $fs.SetLength($Len) } finally { $fs.Dispose() }
}

function Add-ByteTo {
    param([string]$Path)
    $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try { $fs.WriteByte(32) } finally { $fs.Dispose() }
}

function New-FallbackZip {
    # ZIP infra so com Common.ps1 e Validate.ps1 que falha: apos aplicar, o rollback pode ser sabotado por fault point.
    param($Sb, [string]$Name)
    return (New-InfraTestZip $Sb $Name @('Common.ps1') @{ 'scripts/Validate.ps1' = "param([string]`$ProjectRoot, [string]`$BackupRoot, [string]`$IgnoreTransaction)`r`nexit 1`r`n" })
}

Invoke-Case 'C26-infra-fallback-manual' 'Infra: comando independente impresso e fallback seguro (PS-A snapshot / PS-B backup) executados LITERALMENTE a partir da mensagem; scripts\ danificada preservada como evidencia' {
    $bad = @()
    $exe = Get-PowerShellExe
    # A) comando independente impresso quando o rollback FALHA: exato, executado pelo mesmo mecanismo dos demais testes
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r = Invoke-ApplyInfra $sb (New-FallbackZip $sb 'infra_f') 'rollback_file:1:throw'
        if ($r.Code -ne 3) { $bad += ('A: esperado exit 3 (rollback incompleto), obteve {0}: {1}' -f $r.Code, $r.Out) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            $m = [regex]::Match($r.Out, "powershell -NoProfile -ExecutionPolicy Bypass -File '([^']+)' -Recover -ProjectRoot '([^']+)' -BackupRoot '([^']+)'")
            if (-not $m.Success) { $bad += ('A: comando de recuperacao independente ausente da saida: ' + $r.Out) }
            else {
                if ($m.Groups[1].Value -ne (Join-Path $txDir 'scripts_old\Apply-Update.ps1')) { $bad += ('A: caminho do recuperador errado: ' + $m.Groups[1].Value) }
                if ($m.Groups[2].Value -ne $sb.Proj) { $bad += ('A: ProjectRoot errado: ' + $m.Groups[2].Value) }
                if ($m.Groups[3].Value -ne $sb.Bk) { $bad += ('A: BackupRoot errado: ' + $m.Groups[3].Value) }
                $o = Invoke-Native $exe @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $m.Groups[1].Value, '-Recover', '-ProjectRoot', $m.Groups[2].Value, '-BackupRoot', $m.Groups[3].Value)
                if ($o.Code -ne 0) { $bad += ('A: o comando impresso falhou (exit {0}): {1}' -f $o.Code, $o.Out) }
                $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
                if ($diff.Count -gt 0) { $bad += ('A: arvore nao restaurada: ' + ($diff -join '; ')) }
                $st = Read-JsonFile (Join-Path $txDir 'state.json')
                if ([string]$st.status -ne 'rolled_back') { $bad += ('A: transacao deveria ficar rolled_back, esta ' + $st.status) }
            }
            if ($r.Out -notmatch 'FALLBACK MANUAL SEGURO') { $bad += 'A: o fallback seguro deveria ser impresso' }
            if (@(Get-PrintedLines $r.Out 'PS-A').Count -lt 5) { $bad += 'A: faltam linhas PS-A' }
            if (@(Get-PrintedLines $r.Out 'PS-B').Count -lt 5) { $bad += 'A: faltam linhas PS-B' }
            if (@(Get-ChildItem -LiteralPath $txDir -Filter 'RECUPERACAO_MANUAL_*.txt' -File).Count -ne 1) { $bad += 'A: esperado 1 RECUPERACAO_MANUAL_*.txt na transacao' }
            else {
                # comandos longos: o que foi impresso na tela (saida redirecionada) tem de ser IDENTICO ao arquivo gravado
                $ft = [System.IO.File]::ReadAllText(@(Get-ChildItem -LiteralPath $txDir -Filter 'RECUPERACAO_MANUAL_*.txt' -File)[0].FullName)
                foreach ($tg in @('PS-A', 'PS-B')) {
                    if ((@(Get-PrintedLines $ft $tg) -join "`n") -ne (@(Get-PrintedLines $r.Out $tg) -join "`n")) { $bad += ('A: linhas ' + $tg + ' da tela diferem do arquivo (quebra/truncamento da saida?)') }
                }
                $maxLen = (@(Get-PrintedLines $ft 'PS-A') | Measure-Object -Property Length -Maximum).Maximum
                Write-Info ('C26: maior linha PS-A = {0} caracteres' -f $maxLen)
            }
        }
    }
    finally { Remove-Sandbox $sb }
    # B) scripts\ inutilizavel (Common.ps1 truncado): PS-A impresso, executado literalmente, repoe scripts\ e roda -Recover
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r = Invoke-ApplyInfra $sb (New-FallbackZip $sb 'infra_f2') 'rollback_file:1:throw'
        if ($r.Code -ne 3) { $bad += ('B: esperado exit 3, obteve ' + $r.Code) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            $damaged = Join-Path $sb.Proj 'scripts\Common.ps1'
            Set-FileLen $damaged 200
            $damagedHash = Get-FileSha256 $damaged
            $route = Invoke-PrintedRoute $sb $r.Out 'PS-A'
            if ($route.Code -ne 0) { $bad += ('B: PS-A literal falhou (exit {0}): {1}' -f $route.Code, $route.Out) }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('B: arvore nao restaurada: ' + ($diff -join '; ')) }
            $ev = @(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.evidencia_*')
            if ($ev.Count -ne 1) { $bad += ('B: esperada 1 pasta scripts.evidencia_*, ha ' + $ev.Count) }
            elseif ((Get-FileSha256 (Join-Path $ev[0].FullName 'Common.ps1')) -ne $damagedHash) { $bad += 'B: a evidencia deveria conter o Common.ps1 truncado intacto' }
            if (@(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.restore_*').Count -ne 0) { $bad += 'B: sobrou pasta de staging scripts.restore_*' }
            $st = Read-JsonFile (Join-Path $txDir 'state.json')
            if ([string]$st.status -ne 'rolled_back') { $bad += ('B: transacao deveria ficar rolled_back, esta ' + $st.status) }
            $v = Invoke-Tool $sb 'Validate.ps1'
            if ($v.Code -ne 0) { $bad += ('B: Validate falhou apos o fallback: ' + $v.Out) }
        }
    }
    finally { Remove-Sandbox $sb }
    # C) scripts_old adulterado: PS-A literal FALHA sem tocar scripts\ ; PS-B literal (backup pre-update) repoe e recupera
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r = Invoke-ApplyInfra $sb (New-FallbackZip $sb 'infra_f3') 'rollback_file:1:throw'
        if ($r.Code -ne 3) { $bad += ('C: esperado exit 3, obteve ' + $r.Code) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            $damaged = Join-Path $sb.Proj 'scripts\Common.ps1'
            Set-FileLen $damaged 200
            Add-ByteTo (Join-Path $txDir 'scripts_old\Common.ps1')
            $damagedHash = Get-FileSha256 $damaged
            $refused = Invoke-RecoverFromOld $sb $txDir
            if (($refused.Code -ne 1) -or ($refused.Out -notmatch 'divergente') -or ($refused.Out -notmatch 'RECUSADA')) { $bad += ('C: scripts_old adulterado deveria ser recusado (exit {0}): {1}' -f $refused.Code, $refused.Out) }
            $a = Invoke-PrintedRoute $sb $r.Out 'PS-A'
            if ($a.Code -eq 0) { $bad += 'C: PS-A literal deveria falhar com scripts_old adulterado' }
            if ((Get-FileSha256 $damaged) -ne $damagedHash) { $bad += 'C: PS-A alterou scripts\ apesar de o snapshot ser invalido' }
            if (@(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.evidencia_*').Count -ne 0) { $bad += 'C: PS-A nao deveria mover scripts\ quando a verificacao falha' }
            $b = Invoke-PrintedRoute $sb $r.Out 'PS-B'
            # scripts_old nao e confiavel: a recuperacao conclui a TRANSACAO, mas NAO confirma a restauracao integral (exit 4)
            if ($b.Code -ne 4) { $bad += ('C: PS-B literal: esperado exit 4 (transacao recuperada, snapshot nao confiavel), obteve {0}: {1}' -f $b.Code, $b.Out) }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('C: arvore nao restaurada: ' + ($diff -join '; ')) }
            if (@(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.evidencia_*').Count -ne 1) { $bad += 'C: PS-B deveria preservar scripts\ danificada em 1 pasta scripts.evidencia_*' }
        }
    }
    finally { Remove-Sandbox $sb }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C27-infra-recuperacao-dupla-e-interrompida' 'Infra: ambos scripts principais truncados; recuperacao repetida; queda durante a recuperacao + nova tentativa; rollback ausente e corrompido' {
    $bad = @()
    # 1+2) Common.ps1 e Apply-Update.ps1 truncados JUNTOS; recuperacao por scripts_old; repetida; evidencias intactas
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r = Invoke-ApplyInfra $sb (New-InfraTestZip $sb 'infra_d') 'apply_after_begin:3:exit'
        if ($r.Code -ne 99) { $bad += ('dupla: esperado exit 99, obteve ' + $r.Code) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            Set-FileLen (Join-Path $sb.Proj 'scripts\Common.ps1') 200
            Set-FileLen (Join-Path $sb.Proj 'scripts\Apply-Update.ps1') 200
            $main = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover')
            if ($main.Code -eq 0) { $bad += 'dupla: -Recover por scripts\ deveria falhar com os dois scripts truncados' }
            $rec = Invoke-RecoverFromOld $sb $txDir
            if ($rec.Code -ne 0) { $bad += ('dupla: recuperacao por scripts_old falhou (exit {0}): {1}' -f $rec.Code, $rec.Out) }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('dupla: arvore nao restaurada: ' + ($diff -join '; ')) }
            $ev1 = Get-Tree $txDir
            $zipHash = Get-FileSha256 (@(Get-PreUpdateBackups $sb)[0].FullName)
            $rec2 = Invoke-RecoverFromOld $sb $txDir
            if (($rec2.Code -ne 0) -or ($rec2.Out -notmatch 'Nenhuma transacao incompleta')) { $bad += ('repetida: 2a recuperacao deveria ser no-op (exit {0}): {1}' -f $rec2.Code, $rec2.Out) }
            $rec3 = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover')
            if ($rec3.Code -ne 0) { $bad += ('repetida: 3a recuperacao (por scripts\) falhou: ' + $rec3.Out) }
            $diff = Compare-Tree $ev1 (Get-Tree $txDir)
            if ($diff.Count -gt 0) { $bad += ('repetida: evidencias da transacao mudaram: ' + ($diff -join '; ')) }
            if ((Get-FileSha256 (@(Get-PreUpdateBackups $sb)[0].FullName)) -ne $zipHash) { $bad += 'repetida: backup pre-update mudou' }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('repetida: arvore mudou: ' + ($diff -join '; ')) }
        }
    }
    finally { Remove-Sandbox $sb }
    # 3) queda DURANTE a recuperacao (rollback_after_file) e nova tentativa
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r = Invoke-ApplyInfra $sb (New-InfraTestZip $sb 'infra_i') 'apply_after_begin:3:exit'
        if ($r.Code -ne 99) { $bad += ('interrompida: esperado exit 99, obteve ' + $r.Code) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            Set-FileLen (Join-Path $sb.Proj 'scripts\Common.ps1') 200
            Set-FileLen (Join-Path $sb.Proj 'scripts\Apply-Update.ps1') 200
            $q = Invoke-RecoverFromOld $sb $txDir 'rollback_after_file:1:exit'
            if ($q.Code -ne 99) { $bad += ('interrompida: esperado exit 99 durante a recuperacao, obteve {0}: {1}' -f $q.Code, $q.Out) }
            foreach ($keep in @('scripts_old', 'scripts_old.sha256', 'rollback', 'plan.json')) {
                if (-not (Test-Path -LiteralPath (Join-Path $txDir $keep))) { $bad += ('interrompida: evidencia apagada: ' + $keep) }
            }
            $again = Invoke-RecoverFromOld $sb $txDir
            if ($again.Code -ne 0) { $bad += ('interrompida: nova tentativa falhou (exit {0}): {1}' -f $again.Code, $again.Out) }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('interrompida: arvore nao restaurada: ' + ($diff -join '; ')) }
            $st = Read-JsonFile (Join-Path $txDir 'state.json')
            if ([string]$st.status -ne 'rolled_back') { $bad += ('interrompida: transacao deveria ficar rolled_back, esta ' + $st.status) }
        }
    }
    finally { Remove-Sandbox $sb }
    # 4) rollback AUSENTE e CORROMPIDO na rota de infraestrutura (cai no backup pre-update verificado por SHA-256)
    foreach ($mode in @('apagar', 'corromper')) {
        $sb = New-Sandbox
        try {
            Add-UserData $sb
            $before = Get-Tree $sb.Proj
            $r = Invoke-ApplyInfra $sb (New-InfraTestZip $sb 'infra_r') 'apply_after_begin:3:exit'
            if ($r.Code -ne 99) { $bad += ('{0}: esperado exit 99, obteve {1}' -f $mode, $r.Code); continue }
            $txDir = @(Get-TxInfo $sb)[0].Dir
            Set-FileLen (Join-Path $sb.Proj 'scripts\Common.ps1') 200
            Set-FileLen (Join-Path $sb.Proj 'scripts\Apply-Update.ps1') 200
            foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $txDir 'rollback') -Recurse -File)) {
                if ($mode -eq 'apagar') { [System.IO.File]::Delete($f.FullName) } else { Add-ByteTo $f.FullName }
            }
            $rec = Invoke-RecoverFromOld $sb $txDir
            if ($rec.Code -ne 0) { $bad += ('{0}: recuperacao falhou (exit {1}): {2}' -f $mode, $rec.Code, $rec.Out); continue }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0}: arvore nao restaurada: {1}' -f $mode, ($diff -join '; ')) }
        }
        finally { Remove-Sandbox $sb }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C28-infra-arquivo-fora-do-plano' 'Infra: arquivo de scripts\ FORA do plano danificado -> exit 4, nada sobrescrito, diferencas listadas, copia preservada, PS-A literal repoe scripts\ preservando a evidencia' {
    $bad = @()
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r = Invoke-ApplyInfra $sb (New-InfraTestZip $sb 'infra_o' @('Common.ps1')) 'apply_before_validate:1:exit'
        if ($r.Code -ne 99) { $bad += ('esperado exit 99, obteve ' + $r.Code) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            $val = Join-Path $sb.Proj 'scripts\Validate.ps1'
            Set-FileLen $val 200
            $dmgHash = Get-FileSha256 $val
            $rec = Invoke-RecoverFromOld $sb $txDir
            if ($rec.Code -ne 4) { $bad += ('esperado exit 4 (transacao recuperada, scripts\ difere), obteve {0}: {1}' -f $rec.Code, $rec.Out) }
            if ($rec.Out -notmatch 'divergente: Validate\.ps1') { $bad += ('a saida deveria listar "divergente: Validate.ps1": ' + $rec.Out) }
            if ($rec.Out -notmatch 'TRANSACAO recuperada') { $bad += 'a saida deveria dizer que a TRANSACAO foi recuperada' }
            if ($rec.Out -notmatch 'INTEGRAL da infraestrutura NAO') { $bad += 'a saida NAO deve declarar restauracao integral' }
            if ((Get-FileSha256 $val) -ne $dmgHash) { $bad += 'o arquivo fora do plano foi sobrescrito automaticamente' }
            $st = Read-JsonFile (Join-Path $txDir 'state.json')
            if ([string]$st.status -ne 'rolled_back') { $bad += ('transacao deveria ficar rolled_back, esta ' + $st.status) }
            if ([string]$st.scripts_tree -ne 'divergente') { $bad += ('state.scripts_tree deveria ser divergente, e ' + $st.scripts_tree) }
            $dv = @(Get-ChildItem -LiteralPath $txDir -Directory -Filter 'scripts_divergentes_*')
            if (($dv.Count -ne 1) -or ((Get-FileSha256 (Join-Path $dv[0].FullName 'Validate.ps1')) -ne $dmgHash)) { $bad += 'a copia do arquivo divergente deveria estar em scripts_divergentes_*' }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if (($diff.Count -ne 1) -or ($diff[0] -ne 'alterado: scripts/Validate.ps1')) { $bad += ('so Validate.ps1 deveria diferir: ' + ($diff -join '; ')) }
            # fallback seguro: PS-A literal
            $route = Invoke-PrintedRoute $sb $rec.Out 'PS-A'
            if ($route.Code -ne 0) { $bad += ('PS-A literal falhou (exit {0}): {1}' -f $route.Code, $route.Out) }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('apos o PS-A, scripts\ deveria ser identica ao original: ' + ($diff -join '; ')) }
            $ev = @(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.evidencia_*')
            if (($ev.Count -ne 1) -or ((Get-FileSha256 (Join-Path $ev[0].FullName 'Validate.ps1')) -ne $dmgHash)) { $bad += 'scripts\ danificada deveria estar preservada em scripts.evidencia_*' }
            $v = Invoke-Tool $sb 'Validate.ps1'
            if ($v.Code -ne 0) { $bad += ('Validate falhou apos o fallback: ' + $v.Out) }
        }
    }
    finally { Remove-Sandbox $sb }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C29-infra-subdirs-ocultos-vazios' 'Infra: snapshot com subdiretorios e arquivos ocultos; diretorio vazio fora do snapshot (decisao D-029); sobras .bak_/.avalon_tmp_ fora do snapshot e preservadas; extra/ausente detectados' {
    $bad = @()
    foreach ($mode in @('intacta', 'danificada')) {
        $sb = New-Sandbox
        try {
            Add-UserData $sb
            $sc = Join-Path $sb.Proj 'scripts'
            [void][System.IO.Directory]::CreateDirectory((Join-Path $sc 'sub\inner'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $sc 'pasta_vazia'))
            [System.IO.File]::WriteAllText((Join-Path $sc 'sub\inner\x.ps1'), '# arquivo aninhado')
            [System.IO.File]::WriteAllText((Join-Path $sc 'sub\.hid2'), 'oculto aninhado')
            [System.IO.File]::WriteAllText((Join-Path $sc '.oculto.txt'), 'oculto')
            [System.IO.File]::SetAttributes((Join-Path $sc '.oculto.txt'), [System.IO.FileAttributes]::Hidden)
            [System.IO.File]::SetAttributes((Join-Path $sc 'sub\.hid2'), [System.IO.FileAttributes]::Hidden)
            [System.IO.File]::WriteAllText((Join-Path $sc 'Common.ps1.bak_deadbeef'), 'sobra antiga')
            [System.IO.File]::WriteAllText((Join-Path $sc 'Validate.ps1.avalon_tmp_cafebabe'), 'sobra de temporario')
            $resHash = @{}
            foreach ($n in @('Common.ps1.bak_deadbeef', 'Validate.ps1.avalon_tmp_cafebabe')) { $resHash[$n] = Get-FileSha256 (Join-Path $sc $n) }
            $before = Get-TreeCore $sb.Proj
            $r = Invoke-ApplyInfra $sb (New-InfraTestZip $sb 'infra_h' @('Common.ps1')) 'apply_before_validate:1:exit'
            if ($r.Code -ne 99) { $bad += ('{0}: esperado exit 99, obteve {1}: {2}' -f $mode, $r.Code, $r.Out); continue }
            $txDir = @(Get-TxInfo $sb)[0].Dir
            $old = Join-Path $txDir 'scripts_old'
            foreach ($need in @('sub\inner\x.ps1', 'sub\.hid2', '.oculto.txt', 'Common.ps1')) {
                if (-not [System.IO.File]::Exists((Join-Path $old $need))) { $bad += ('{0}: snapshot sem {1}' -f $mode, $need) }
            }
            foreach ($no in @('Common.ps1.bak_deadbeef', 'Validate.ps1.avalon_tmp_cafebabe')) {
                if ([System.IO.File]::Exists((Join-Path $old $no))) { $bad += ('{0}: a sobra {1} nao deveria entrar no snapshot' -f $mode, $no) }
            }
            if ([System.IO.Directory]::Exists((Join-Path $old 'pasta_vazia'))) { $bad += ('{0}: diretorio vazio nao deveria ser capturado (D-029)' -f $mode) }
            $plan = Read-JsonFile (Join-Path $txDir 'plan.json')
            $skipped = @($plan.scripts_snapshot_skipped | ForEach-Object { [string]$_ })
            if (($skipped -notcontains 'Common.ps1.bak_deadbeef') -or ($skipped -notcontains 'Validate.ps1.avalon_tmp_cafebabe')) { $bad += ('{0}: plan.json deveria registrar as sobras ignoradas: {1}' -f $mode, ($skipped -join ',')) }
            $sums = [System.IO.File]::ReadAllText((Join-Path $txDir 'scripts_old.sha256'))
            if (($sums -notmatch '\*sub/inner/x\.ps1') -or ($sums -notmatch '\*\.oculto\.txt') -or ($sums -notmatch '\*sub/\.hid2')) { $bad += ('{0}: scripts_old.sha256 deveria listar aninhados e ocultos' -f $mode) }
            if ($mode -eq 'danificada') {
                [System.IO.File]::SetAttributes((Join-Path $sc '.oculto.txt'), [System.IO.FileAttributes]::Normal)
                [System.IO.File]::Delete((Join-Path $sc '.oculto.txt'))
                Set-FileLen (Join-Path $sc 'sub\inner\x.ps1') 5
                [System.IO.File]::WriteAllText((Join-Path $sc 'extra_usuario.ps1'), '# criado depois do snapshot')
            }
            $rec = Invoke-RecoverFromOld $sb $txDir
            $st = Read-JsonFile (Join-Path $txDir 'state.json')
            if ($mode -eq 'intacta') {
                if ($rec.Code -ne 0) { $bad += ('intacta: esperado exit 0, obteve {0}: {1}' -f $rec.Code, $rec.Out) }
                if ([string]$st.scripts_tree -ne 'identica') { $bad += ('intacta: scripts_tree deveria ser identica, e ' + $st.scripts_tree) }
            }
            else {
                if ($rec.Code -ne 4) { $bad += ('danificada: esperado exit 4, obteve {0}: {1}' -f $rec.Code, $rec.Out) }
                foreach ($pat in @('ausente: \.oculto\.txt', 'divergente: sub/inner/x\.ps1', 'extra: extra_usuario\.ps1')) {
                    if ($rec.Out -notmatch $pat) { $bad += ('danificada: a saida deveria listar "{0}": {1}' -f $pat, $rec.Out) }
                }
                if ([string]$st.scripts_tree -ne 'divergente') { $bad += 'danificada: scripts_tree deveria ser divergente' }
                if (-not [System.IO.File]::Exists((Join-Path $sc 'extra_usuario.ps1'))) { $bad += 'danificada: o arquivo extra do usuario foi apagado' }
                $dv = @(Get-ChildItem -LiteralPath $txDir -Directory -Filter 'scripts_divergentes_*')
                if (($dv.Count -ne 1) -or (-not [System.IO.File]::Exists((Join-Path $dv[0].FullName 'extra_usuario.ps1'))) -or (-not [System.IO.File]::Exists((Join-Path $dv[0].FullName 'sub\inner\x.ps1')))) { $bad += 'danificada: copias dos divergentes/extras deveriam estar em scripts_divergentes_*' }
            }
            # comum: sobras e pasta vazia preservadas; sobras nunca contam como divergencia
            foreach ($n in @('Common.ps1.bak_deadbeef', 'Validate.ps1.avalon_tmp_cafebabe')) {
                $p = Join-Path $sc $n
                if ((-not [System.IO.File]::Exists($p)) -or ((Get-FileSha256 $p) -ne $resHash[$n])) { $bad += ('{0}: a sobra {1} deveria continuar intacta' -f $mode, $n) }
                if ($rec.Out -match ('(ausente|divergente|extra): ' + [regex]::Escape($n))) { $bad += ('{0}: a sobra {1} nao e divergencia' -f $mode, $n) }
            }
            if (-not [System.IO.Directory]::Exists((Join-Path $sc 'pasta_vazia'))) { $bad += ('{0}: o diretorio vazio nao deveria ser apagado' -f $mode) }
            if (-not (([System.IO.File]::GetAttributes((Join-Path $sc 'sub\.hid2')) -band [System.IO.FileAttributes]::Hidden) -eq [System.IO.FileAttributes]::Hidden)) { $bad += ('{0}: sub\.hid2 deveria continuar oculto' -f $mode) }
            if ($mode -eq 'intacta') {
                $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
                if ($diff.Count -gt 0) { $bad += ('intacta: arvore nao restaurada: ' + ($diff -join '; ')) }
            }
        }
        finally { Remove-Sandbox $sb }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C30-infra-evidencias-repetidas' 'Infra: fallback repetido nunca sobrescreve evidencias (nomes exclusivos por execucao; reexecucao do mesmo comando falha sem alterar nada)' {
    $bad = @()
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r1 = Invoke-ApplyInfra $sb (New-FallbackZip $sb 'infra_e') 'rollback_file:1:throw'
        if ($r1.Code -ne 3) { $bad += ('1a: esperado exit 3, obteve ' + $r1.Code) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            Start-Sleep -Seconds 1
            $r2 = Invoke-Tool $sb 'Apply-Update.ps1' @('-Recover') 'rollback_file:1:throw'
            if ($r2.Code -ne 3) { $bad += ('2a: esperado exit 3, obteve {0}: {1}' -f $r2.Code, $r2.Out) }
            $l1 = (Get-PrintedLines $r1.Out 'PS-A') -join "`n"
            $l2 = (Get-PrintedLines $r2.Out 'PS-A') -join "`n"
            if (($l1 -eq '') -or ($l1 -eq $l2)) { $bad += 'as duas impressoes deveriam ter nomes exclusivos diferentes' }
            $files = @(Get-ChildItem -LiteralPath $txDir -Filter 'RECUPERACAO_MANUAL_*.txt' -File)
            if ($files.Count -ne 2) { $bad += ('esperados 2 arquivos RECUPERACAO_MANUAL_*.txt, ha ' + $files.Count) }
            Set-FileLen (Join-Path $sb.Proj 'scripts\Common.ps1') 200
            $a1 = Invoke-PrintedRoute $sb $r1.Out 'PS-A'
            if ($a1.Code -ne 0) { $bad += ('PS-A #1 falhou (exit {0}): {1}' -f $a1.Code, $a1.Out) }
            $ev1 = @(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.evidencia_*')
            if ($ev1.Count -ne 1) { $bad += ('apos PS-A #1 esperada 1 evidencia, ha ' + $ev1.Count) }
            else {
                $ev1Dir = $ev1[0].FullName
                $ev1Tree = Get-Tree $ev1Dir
                # 2a rota (outro nome exclusivo) com scripts\ danificada de novo
                Set-FileLen (Join-Path $sb.Proj 'scripts\Validate.ps1') 200
                $a2 = Invoke-PrintedRoute $sb $r2.Out 'PS-A'
                if ($a2.Code -ne 0) { $bad += ('PS-A #2 falhou (exit {0}): {1}' -f $a2.Code, $a2.Out) }
                $ev2 = @(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.evidencia_*')
                if ($ev2.Count -ne 2) { $bad += ('apos PS-A #2 esperadas 2 evidencias, ha ' + $ev2.Count) }
                $diff = Compare-Tree $ev1Tree (Get-Tree $ev1Dir)
                if ($diff.Count -gt 0) { $bad += ('a 1a evidencia foi alterada: ' + ($diff -join '; ')) }
                # reexecutar o MESMO comando: tem de falhar (destino de evidencia ja existe) sem tocar em nada
                $core = Get-TreeCore $sb.Proj
                $again = Invoke-PrintedRoute $sb $r1.Out 'PS-A'
                if ($again.Code -eq 0) { $bad += 'reexecutar o mesmo PS-A deveria falhar (evidencia existente)' }
                $diff = Compare-Tree $ev1Tree (Get-Tree $ev1Dir)
                if ($diff.Count -gt 0) { $bad += ('reexecucao alterou a 1a evidencia: ' + ($diff -join '; ')) }
                $diff = Compare-Tree $core (Get-TreeCore $sb.Proj)
                if ($diff.Count -gt 0) { $bad += ('reexecucao alterou scripts\: ' + ($diff -join '; ')) }
            }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('arvore final diferente do original: ' + ($diff -join '; ')) }
        }
    }
    finally { Remove-Sandbox $sb }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C31-infra-fallback-interrompido' 'Infra: fallback PS-A parado entre os dois Directory.Move (scripts\ ausente): staging e evidencia preservados, comandos incompativeis falham sem alterar nada, os 2 ultimos comandos concluem' {
    # Limite honesto: o teste nao mata o processo DENTRO de um Directory.Move; ele encerra a rota depois do 4o comando
    # (processo separado). Como cada Move e uma renomeacao atomica, o estado em disco e o mesmo que uma queda deixaria.
    $bad = @()
    $sb = New-Sandbox
    try {
        Add-UserData $sb
        $before = Get-Tree $sb.Proj
        $r = Invoke-ApplyInfra $sb (New-FallbackZip $sb 'infra_w') 'rollback_file:1:throw'
        if ($r.Code -ne 3) { $bad += ('esperado exit 3, obteve ' + $r.Code) }
        else {
            $txDir = @(Get-TxInfo $sb)[0].Dir
            $scr = Join-Path $sb.Proj 'scripts'
            $damaged = Join-Path $scr 'Common.ps1'
            Set-FileLen $damaged 200
            $damagedHash = Get-FileSha256 $damaged
            $lines = @(Get-PrintedLines $r.Out 'PS-A')
            if ($lines.Count -ne 6) { $bad += ('PS-A deveria ter 6 comandos, tem ' + $lines.Count) }
            elseif (($lines[3] -notmatch 'Directory\]::Move') -or ($lines[4] -notmatch 'Directory\]::Move') -or ($lines[3] -eq $lines[4])) { $bad += 'os comandos 4 e 5 deveriam ser os dois Directory.Move distintos' }
            else {
                $p1 = Invoke-PrintedRoute $sb $r.Out 'PS-A' 0 3
                if ($p1.Code -ne 0) { $bad += ('comandos 1-4 falharam (exit {0}): {1}' -f $p1.Code, $p1.Out) }
                if ([System.IO.Directory]::Exists($scr)) { $bad += 'apos o comando 4, scripts\ deveria estar ausente' }
                $stg = @(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.restore_*')
                $ev = @(Get-ChildItem -LiteralPath $sb.Proj -Directory -Filter 'scripts.evidencia_*')
                $st0 = Read-JsonFile (Join-Path $txDir 'state.json')
                if ([string]$st0.status -ne 'rollback_failed') { $bad += ('na janela a transacao deveria continuar rollback_failed, esta ' + $st0.status) }
                if (($stg.Count -ne 1) -or ($ev.Count -ne 1)) { $bad += 'esperados 1 staging e 1 evidencia na janela' }
                else {
                    $stgDir = $stg[0].FullName
                    $evDir = $ev[0].FullName
                    $stgTree = Get-Tree $stgDir
                    $evTree = Get-Tree $evDir
                    # o staging e uma copia COMPLETA e identica do snapshot (nao parcial)
                    $d = Compare-Tree (Get-Tree (Join-Path $txDir 'scripts_old')) $stgTree
                    if ($d.Count -gt 0) { $bad += ('o staging deveria ser identico a scripts_old: ' + ($d -join '; ')) }
                    if ((Get-FileSha256 (Join-Path $evDir 'Common.ps1')) -ne $damagedHash) { $bad += 'a evidencia deveria conter o Common.ps1 truncado' }
                    # comandos incompativeis com o estado atual: devem FALHAR sem tocar em staging, evidencia ou scripts\
                    $incompat = @(
                        @{ n = 'PS-A inteiro de novo'; a = 0; b = 5 },
                        @{ n = 'repetir so a copia para o staging (cmd 2)'; a = 1; b = 1 },
                        @{ n = 'repetir so a preservacao de scripts\ (cmd 4)'; a = 3; b = 3 }
                    )
                    foreach ($c in $incompat) {
                        $x = Invoke-PrintedRoute $sb $r.Out 'PS-A' $c.a $c.b
                        if ($x.Code -eq 0) { $bad += ('{0}: deveria falhar na janela' -f $c.n) }
                        if ((Compare-Tree $stgTree (Get-Tree $stgDir)).Count -gt 0) { $bad += ('{0}: alterou o staging' -f $c.n) }
                        if ((Compare-Tree $evTree (Get-Tree $evDir)).Count -gt 0) { $bad += ('{0}: alterou a evidencia' -f $c.n) }
                        if ([System.IO.Directory]::Exists($scr)) { $bad += ('{0}: nao deveria criar scripts\' -f $c.n) }
                    }
                    # instrucao impressa: os comandos restantes (5 e 6) concluem
                    $p2 = Invoke-PrintedRoute $sb $r.Out 'PS-A' 4 5
                    if ($p2.Code -ne 0) { $bad += ('comandos 5-6 falharam (exit {0}): {1}' -f $p2.Code, $p2.Out) }
                    if ([System.IO.Directory]::Exists($stgDir)) { $bad += 'o staging deveria ter sido promovido (nao pode sobrar)' }
                    $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
                    if ($diff.Count -gt 0) { $bad += ('arvore final difere do original por hash: ' + ($diff -join '; ')) }
                    $st = Read-JsonFile (Join-Path $txDir 'state.json')
                    if ([string]$st.status -ne 'rolled_back') { $bad += ('transacao deveria ficar rolled_back, esta ' + $st.status) }
                    if ((Compare-Tree $evTree (Get-Tree $evDir)).Count -gt 0) { $bad += 'a evidencia mudou ao concluir' }
                    # repetir comandos DEPOIS de concluido: tambem falha, sem tocar em scripts\ nem na evidencia
                    $coreDone = Get-TreeCore $sb.Proj
                    foreach ($c in @(@{ n = 'promover de novo (cmd 5)'; a = 4; b = 4 }, @{ n = 'preservar de novo (cmd 4)'; a = 3; b = 3 }, @{ n = 'PS-A inteiro depois de concluido'; a = 0; b = 5 })) {
                        $x = Invoke-PrintedRoute $sb $r.Out 'PS-A' $c.a $c.b
                        if ($x.Code -eq 0) { $bad += ('{0}: deveria falhar apos a conclusao' -f $c.n) }
                        if ((Compare-Tree $coreDone (Get-TreeCore $sb.Proj)).Count -gt 0) { $bad += ('{0}: alterou scripts\ ou o projeto' -f $c.n) }
                        if ((Compare-Tree $evTree (Get-Tree $evDir)).Count -gt 0) { $bad += ('{0}: alterou a evidencia' -f $c.n) }
                    }
                }
            }
        }
    }
    finally { Remove-Sandbox $sb }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

Invoke-Case 'C32-infra-arquivo-bloqueado' 'Infra: File.Replace falha de fato com arquivo bloqueado (FileShare.Read, sem Delete; inclusive o proprio Apply-Update.ps1) -> exit 2, rollback concluido, sem temporarios, arvore intacta' {
    $bad = @()
    foreach ($lockName in @('Backup.ps1', 'Apply-Update.ps1')) {
        $sb = New-Sandbox
        try {
            Add-UserData $sb
            $before = Get-Tree $sb.Proj
            $bakBefore = @(Get-LeftoverFiles $sb.Proj '*.bak_*').Count
            $zip = New-InfraTestZip $sb 'infra_l' @('Backup.ps1', 'Common.ps1', 'Apply-Update.ps1')
            $target = Join-Path $sb.Proj ('scripts\' + $lockName)
            $targetHash = Get-FileSha256 $target
            # bloqueio EXPLICITO: leitura permitida a outros, mas sem FileShare.Delete/Write => Replace/Delete/Move sao proibidos
            $lock = New-Object System.IO.FileStream($target, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
            $r = $null
            try {
                # precondicao PROVADA no proprio arquivo: com o bloqueio, File.Replace lanca IOException (copia identica => nada muda)
                $pf = $target + '.preflight_tmp'
                $pfBak = $target + '.preflight_bak'
                [System.IO.File]::Copy($target, $pf)
                $blocked = $false
                try { [System.IO.File]::Replace($pf, $target, $pfBak) }
                catch [System.IO.IOException] { $blocked = $true }
                foreach ($x in @($pf, $pfBak)) { if ([System.IO.File]::Exists($x)) { [System.IO.File]::Delete($x) } }
                if (-not $blocked) { $bad += ('{0}: precondicao falhou: o bloqueio nao impediu File.Replace' -f $lockName) }
                else { $r = Invoke-ApplyInfra $sb $zip }
            }
            finally { $lock.Dispose() }
            if ($null -eq $r) { continue }
            if ($r.Code -ne 2) { $bad += ('{0}: esperado exit 2 (revertido), obteve {1}: {2}' -f $lockName, $r.Code, $r.Out); continue }
            if ($r.Out -notmatch 'Rollback concluido') { $bad += ('{0}: a saida deveria confirmar "Rollback concluido": {1}' -f $lockName, $r.Out) }
            $tx = @(Get-TxInfo $sb)
            if (($tx.Count -ne 1) -or ($tx[0].Status -ne 'rolled_back')) { $bad += ('{0}: esperava 1 transacao rolled_back' -f $lockName); continue }
            # a falha ocorreu NA troca do arquivo bloqueado: BEGIN e TMP registrados, DONE nunca
            $jl = @(Read-JournalLines (Join-Path $tx[0].Dir 'journal.log'))
            $rel = 'scripts/' + $lockName
            if (@($jl | Where-Object { $_ -eq ("BEGIN`t" + $rel) }).Count -ne 1) { $bad += ('{0}: journal deveria ter BEGIN do arquivo bloqueado' -f $lockName) }
            if (@($jl | Where-Object { $_ -eq ("DONE`t" + $rel) }).Count -ne 0) { $bad += ('{0}: journal NAO deveria ter DONE do arquivo bloqueado' -f $lockName) }
            if (@($jl | Where-Object { $_ -like ("TMP`t" + $rel + '.avalon_tmp_*') }).Count -ne 1) { $bad += ('{0}: journal deveria registrar o temporario do arquivo bloqueado' -f $lockName) }
            $diff = Compare-Tree $before (Get-TreeCore $sb.Proj)
            if ($diff.Count -gt 0) { $bad += ('{0}: arvore nao restaurada: {1}' -f $lockName, ($diff -join '; ')) }
            if ((Get-FileSha256 $target) -ne $targetHash) { $bad += ('{0}: o arquivo bloqueado mudou' -f $lockName) }
            if (@(Get-LeftoverFiles $sb.Proj '*.avalon_tmp_*').Count -gt 0) { $bad += ('{0}: sobrou temporario da atualizacao' -f $lockName) }
            if (@(Get-LeftoverFiles $sb.Proj '*.preflight_*').Count -gt 0) { $bad += ('{0}: sobrou arquivo da precondicao' -f $lockName) }
            if (@(Get-LeftoverFiles $sb.Proj '*.bak_*').Count -ne $bakBefore) { $bad += ('{0}: quantidade de .bak_ mudou' -f $lockName) }
            if (@(Get-PreUpdateBackups $sb).Count -ne 1) { $bad += ('{0}: backup pre-update deveria estar preservado' -f $lockName) }
            $v = Invoke-Tool $sb 'Validate.ps1'
            if ($v.Code -ne 0) { $bad += ('{0}: Validate falhou apos o rollback: {1}' -f $lockName, $v.Out) }
        }
        finally { Remove-Sandbox $sb }
    }
    Assert-That ($bad.Count -eq 0) ($bad -join ' | ')
}

# ---------------------------------------------------------------------
# Resumo
# ---------------------------------------------------------------------
if ($null -ne $script:OldBk) { $env:AVALON_BACKUP_ROOT = $script:OldBk } else { Remove-Item Env:\AVALON_BACKUP_ROOT -ErrorAction SilentlyContinue }
if ($null -ne $script:OldFault) { $env:AVALON_FAULT = $script:OldFault } else { Remove-Item Env:\AVALON_FAULT -ErrorAction SilentlyContinue }

$all = @($script:Results)
$nPass = @($all | Where-Object { $_.status -eq 'PASS' }).Count
$nFail = @($all | Where-Object { $_.status -eq 'FAIL' }).Count
$nSkip = @($all | Where-Object { $_.status -eq 'SKIP' }).Count
Write-Host ''
Write-Host ('RESUMO: {0} aprovados, {1} falhas, {2} ignorados (SKIP) de {3} casos' -f $nPass, $nFail, $nSkip, $all.Count)
if ($nSkip -gt 0) { Write-Warn 'SKIP = NAO verificado neste computador (ex.: links simbolicos sem privilegio). Nao conta como aprovado.' }

if ($WriteReport) {
    try {
        $reportPath = Join-Path $script:Src 'reports\TEST_RESULTS.json'
        $obj = Read-JsonFile $reportPath
        if ($null -eq $obj) { throw 'TEST_RESULTS.json ausente ou ilegivel.' }
        $checks = @()
        foreach ($c in $all) { $checks += [ordered]@{ id = $c.id; status = $c.status; message = $c.message } }
        $run = [ordered]@{
            id              = 'infra-test-' + (Get-Date).ToString('yyyyMMdd-HHmmss')
            timestamp       = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
            source          = 'windows-Test-Infrastructure.ps1'
            category        = 'automated_test'
            executed_on     = 'windows'
            environment     = ('PowerShell {0}; {1}' -f $PSVersionTable.PSVersion, [System.Environment]::OSVersion.VersionString)
            project_version = (Get-AvalonVersion $script:Src)
            summary         = [ordered]@{ pass = $nPass; fail = $nFail; skip = $nSkip }
            checks          = $checks
        }
        $runs = @($obj.runs) + @($run)
        $obj.runs = @($runs | Select-Object -Last 30)
        Write-JsonAtomic $reportPath $obj
        Write-Info ('Relatorio atualizado: ' + $reportPath)
    }
    catch { Write-Warn ('Nao foi possivel gravar o relatorio: ' + $_.Exception.Message) }
}

if ($nFail -gt 0) { Write-Fail 'HA FALHAS: copie a saida acima e envie ao Claude.'; exit 1 }
Write-Ok 'Nenhuma falha.'
exit 0
