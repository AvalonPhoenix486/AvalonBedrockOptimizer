<#
.SYNOPSIS
  Valida a estrutura e os arquivos do projeto (Etapa 0).
.DESCRIPTION
  Verifica: estrutura de pastas/arquivos, scripts .ps1 (somente ASCII e sintaxe via parser do PowerShell),
  JSON validos, documentos de estado obrigatorios, local dos backups e situacao do Git.
  Codigo de saida: 0 = sem FALHAS (avisos permitidos); 1 = ha FALHAS.
.PARAMETER WriteReport
  Acrescenta uma execucao ao reports\TEST_RESULTS.json (mantem as ultimas 30).
.EXAMPLE
  .\scripts\Validate.ps1
#>
[CmdletBinding()]
param(
    [string]$ProjectRoot = '',
    [string]$BackupRoot = '',
    [string]$IgnoreTransaction = '',
    [switch]$WriteReport
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
$ProjectRoot = (Resolve-FullPath $ProjectRoot).TrimEnd('\')

$script:results = New-Object System.Collections.ArrayList

function Add-Check {
    param([string]$Id, [string]$Status, [string]$Message)
    [void]$script:results.Add([pscustomobject]@{ id = $Id; status = $Status; message = $Message })
    $color = 'Gray'
    if ($Status -eq 'PASS') { $color = 'Green' }
    elseif ($Status -eq 'FAIL') { $color = 'Red' }
    elseif ($Status -eq 'WARN') { $color = 'Yellow' }
    Write-Host ('[{0}] {1} - {2}' -f $Status, $Id, $Message) -ForegroundColor $color
}

function Read-TextUtf8 {
    param([string]$Path)
    return [System.IO.File]::ReadAllText($Path, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Host ('=== Validate: ' + $ProjectRoot + ' ===')

# ---- 1. Estrutura -----------------------------------------------------
foreach ($d in @('docs', 'reports', 'scripts', 'src', 'tests', 'tools')) {
    if (Test-Path -LiteralPath (Join-Path $ProjectRoot $d) -PathType Container) { Add-Check ('estrutura.pasta.' + $d) 'PASS' ('pasta presente: ' + $d) }
    else { Add-Check ('estrutura.pasta.' + $d) 'FAIL' ('pasta ausente: ' + $d) }
}
$reqFiles = @(
    'README.md', 'VERSION', 'Setup.cmd', '.gitignore', '.gitattributes',
    'docs\PROJECT_STATE.md', 'docs\ARCHITECTURE.md', 'docs\DECISIONS.md', 'docs\TASKS.md',
    'reports\TEST_RESULTS.json',
    'scripts\Common.ps1', 'scripts\Backup.ps1', 'scripts\Restore.ps1', 'scripts\Create-Handoff.ps1',
    'scripts\Apply-Update.ps1', 'scripts\Setup.ps1', 'scripts\Validate.ps1', 'scripts\Checkpoint.ps1',
    'tests\Test-Infrastructure.ps1'
)
foreach ($f in $reqFiles) {
    $p = Join-Path $ProjectRoot $f
    if ((Test-Path -LiteralPath $p -PathType Leaf) -and ((Get-Item -LiteralPath $p).Length -gt 0)) { Add-Check ('estrutura.arquivo.' + $f) 'PASS' ('presente e nao vazio: ' + $f) }
    else { Add-Check ('estrutura.arquivo.' + $f) 'FAIL' ('ausente ou vazio: ' + $f) }
}

# ---- 2. Scripts PowerShell -------------------------------------------
$ps1Files = @()
foreach ($sd in @('scripts', 'tests')) {
    $sdir = Join-Path $ProjectRoot $sd
    if (Test-Path -LiteralPath $sdir -PathType Container) { $ps1Files += @(Get-ChildItem -LiteralPath $sdir -Filter '*.ps1' -File) }
}
if ($ps1Files.Count -gt 0) {
    foreach ($f in $ps1Files) {
        $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
        $nonAscii = 0
        foreach ($b in $bytes) { if ($b -gt 127) { $nonAscii++ } }
        if ($nonAscii -gt 0) { Add-Check ('ps1.ascii.' + (Get-RelativePath $ProjectRoot $f.FullName)) 'FAIL' ('contem {0} bytes nao-ASCII (quebra no PS 5.1)' -f $nonAscii) }
        else { Add-Check ('ps1.ascii.' + (Get-RelativePath $ProjectRoot $f.FullName)) 'PASS' 'somente ASCII' }
        $tokens = $null
        $errs = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
        if ($null -ne $errs -and @($errs).Count -gt 0) {
            $e0 = @($errs)[0]
            Add-Check ('ps1.sintaxe.' + (Get-RelativePath $ProjectRoot $f.FullName)) 'FAIL' ('erro de sintaxe na linha {0}: {1}' -f $e0.Extent.StartLineNumber, $e0.Message)
        }
        else { Add-Check ('ps1.sintaxe.' + (Get-RelativePath $ProjectRoot $f.FullName)) 'PASS' 'sintaxe valida (parser do PowerShell)' }
    }
}

# ---- 3. JSON ----------------------------------------------------------
$jsonFiles = @(Get-ChildItem -LiteralPath $ProjectRoot -Recurse -Filter '*.json' -File -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -notmatch '\\\.git\\' -and $_.FullName -notmatch '\\__pycache__\\' })
foreach ($j in $jsonFiles) {
    $rel = Get-RelativePath $ProjectRoot $j.FullName
    try {
        $null = (Read-TextUtf8 $j.FullName) | ConvertFrom-Json
        Add-Check ('json.' + $rel) 'PASS' 'JSON valido'
    }
    catch { Add-Check ('json.' + $rel) 'FAIL' ('JSON invalido: ' + $_.Exception.Message) }
}
$trPath = Join-Path $ProjectRoot 'reports\TEST_RESULTS.json'
if (Test-Path -LiteralPath $trPath -PathType Leaf) {
    try {
        $tr = (Read-TextUtf8 $trPath) | ConvertFrom-Json
        $names = @($tr.PSObject.Properties.Name)
        if (($names -contains 'schema_version') -and ($names -contains 'runs')) { Add-Check 'json.test_results.schema' 'PASS' 'TEST_RESULTS.json tem schema_version e runs' }
        else { Add-Check 'json.test_results.schema' 'FAIL' 'TEST_RESULTS.json sem schema_version/runs' }
    }
    catch { Add-Check 'json.test_results.schema' 'FAIL' 'TEST_RESULTS.json ilegivel' }
}

# ---- 4. Documentos de estado -----------------------------------------
$statePath = Join-Path $ProjectRoot 'docs\PROJECT_STATE.md'
if (Test-Path -LiteralPath $statePath -PathType Leaf) {
    $state = Read-TextUtf8 $statePath
    foreach ($k in @('ETAPA_ATUAL', 'ULTIMA_ETAPA_CONCLUIDA', 'TAREFA_EM_ANDAMENTO', 'ULTIMO_CHECKPOINT', 'PROXIMA_ACAO')) {
        if ($state -match ('(?m)^- ' + $k + ':')) { Add-Check ('docs.state.' + $k) 'PASS' ('PROJECT_STATE.md contem ' + $k) }
        else { Add-Check ('docs.state.' + $k) 'FAIL' ('PROJECT_STATE.md sem a linha "- ' + $k + ':"') }
    }
}
$tasksPath = Join-Path $ProjectRoot 'docs\TASKS.md'
if (Test-Path -LiteralPath $tasksPath -PathType Leaf) {
    $tasks = Read-TextUtf8 $tasksPath
    $secs = @{ 'Concluidas' = '(?m)^## Conclu.das'; 'EmAndamento' = '(?m)^## Em andamento'; 'Proximas' = '(?m)^## Pr.ximas'; 'Bloqueadas' = '(?m)^## Bloqueadas'; 'PendentesDeTeste' = '(?m)^## Pendentes de teste' }
    foreach ($k in $secs.Keys) {
        if ($tasks -match $secs[$k]) { Add-Check ('docs.tasks.' + $k) 'PASS' ('TASKS.md contem a secao ' + $k) }
        else { Add-Check ('docs.tasks.' + $k) 'FAIL' ('TASKS.md sem a secao ' + $k) }
    }
}
foreach ($f in @('docs\ARCHITECTURE.md', 'docs\DECISIONS.md')) {
    $p = Join-Path $ProjectRoot $f
    if ((Test-Path -LiteralPath $p -PathType Leaf) -and ((Get-Item -LiteralPath $p).Length -gt 200)) { Add-Check ('docs.conteudo.' + $f) 'PASS' 'documento com conteudo' }
    else { Add-Check ('docs.conteudo.' + $f) 'FAIL' ('documento ausente ou praticamente vazio: ' + $f) }
}

# ---- 5. Backups e ambiente --------------------------------------------
try {
    $br = $BackupRoot
    if (-not $br) { $br = $env:AVALON_BACKUP_ROOT }
    if (-not $br) { $br = Get-DefaultBackupRoot $ProjectRoot }
    $br = (Resolve-FullPath $br).TrimEnd('\')
    if ((Test-PathInside $br $ProjectRoot) -or (Test-PathInside $ProjectRoot $br)) { Add-Check 'backup.local' 'FAIL' ('pasta de backups dentro do projeto (ou contendo-o): ' + $br) }
    else { Add-Check 'backup.local' 'PASS' ('backups ficam fora do projeto: ' + $br) }
    if (Test-Path -LiteralPath $br -PathType Container) {
        $zips = @(Get-ChildItem -LiteralPath $br -Filter 'Avalon_*.zip' -File -ErrorAction SilentlyContinue)
        Add-Check 'backup.existentes' 'INFO' ('{0} backup(s) ZIP encontrado(s) na pasta de backups' -f $zips.Count)
    }
    else { Add-Check 'backup.existentes' 'INFO' 'pasta de backups ainda nao existe (sera criada pelo Setup/Backup)' }
    # Transacoes de atualizacao incompletas: o projeto pode estar em estado intermediario (queda durante Apply-Update).
    $pend = @(Get-IncompleteTransactions $br $IgnoreTransaction)
    if ($pend.Count -gt 0) {
        Add-Check 'transacao.pendente' 'FAIL' ('{0} transacao(s) de atualizacao incompleta(s) (ultima: {1}, estado {2}). Rode: .\scripts\Apply-Update.ps1 -Recover' -f $pend.Count, $pend[0].Id, $pend[0].Status)
    }
    else { Add-Check 'transacao.pendente' 'PASS' 'nenhuma transacao de atualizacao incompleta' }
    $stg = Join-Path $br 'staging'
    if (Test-Path -LiteralPath $stg -PathType Container) {
        $orph = @(Get-ChildItem -LiteralPath $stg -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'upd_*' })
        if ($orph.Count -gt 0) { Add-Check 'backup.staging_residual' 'WARN' ('{0} area(s) temporaria(s) residual(is) em {1} (sobras de execucao interrompida; podem ser apagadas manualmente)' -f $orph.Count, $stg) }
    }
}
catch { Add-Check 'backup.local' 'FAIL' $_.Exception.Message }

if ($ProjectRoot.Length -gt 120) { Add-Check 'ambiente.caminho' 'WARN' ('caminho do projeto longo ({0} caracteres); prefira algo como C:\Dev\AvalonBedrockOptimizer' -f $ProjectRoot.Length) }
else { Add-Check 'ambiente.caminho' 'PASS' 'comprimento do caminho do projeto adequado' }
if ($ProjectRoot -match 'OneDrive') { Add-Check 'ambiente.onedrive' 'WARN' 'projeto dentro do OneDrive: a sincronizacao pode interferir no Git e nos backups' }
if ($PSVersionTable.PSVersion.Major -lt 5) { Add-Check 'ambiente.powershell' 'FAIL' ('PowerShell {0} e antigo; requer 5.1 ou superior' -f $PSVersionTable.PSVersion) }
else { Add-Check 'ambiente.powershell' 'PASS' ('PowerShell ' + $PSVersionTable.PSVersion) }
if ($env:AVALON_FAULT) { Add-Check 'ambiente.avalon_fault' 'WARN' ('variavel AVALON_FAULT definida ("{0}"): injecao de falhas SO para testes; remova com  Remove-Item Env:\AVALON_FAULT' -f $env:AVALON_FAULT) }

$strayZips = @(Get-ChildItem -LiteralPath $ProjectRoot -Filter '*.zip' -File -ErrorAction SilentlyContinue)
if ($strayZips.Count -gt 0) { Add-Check 'ambiente.zips_na_raiz' 'WARN' ('{0} ZIP(s) na raiz do projeto; guarde-os fora dele' -f $strayZips.Count) }

# ---- 6. Git (informativo) ---------------------------------------------
if (-not (Test-GitAvailable)) {
    Add-Check 'git.disponivel' 'WARN' 'Git nao encontrado no PATH (instale: winget install --id Git.Git -e)'
}
elseif (-not (Test-GitRepo $ProjectRoot)) {
    Add-Check 'git.repositorio' 'WARN' 'repositorio Git ainda nao inicializado (rode Setup.cmd)'
}
else {
    $br2 = Invoke-Git $ProjectRoot @('rev-parse', '--abbrev-ref', 'HEAD')
    $hd = Invoke-Git $ProjectRoot @('log', '-1', '--format=%h %s')
    $st = Invoke-Git $ProjectRoot @('status', '--porcelain')
    $branchTxt = 'sem commits'
    if ($br2.ExitCode -eq 0 -and $br2.Output.Count -gt 0) { $branchTxt = $br2.Output[0] }
    $headTxt = 'nenhum commit ainda'
    if ($hd.ExitCode -eq 0 -and $hd.Output.Count -gt 0) { $headTxt = $hd.Output[0] }
    $dirty = 0
    if ($st.ExitCode -eq 0) { $dirty = @($st.Output | Where-Object { $_.Trim().Length -gt 0 }).Count }
    Add-Check 'git.estado' 'INFO' ('ramo: {0}; ultimo commit: {1}; alteracoes nao commitadas: {2}' -f $branchTxt, $headTxt, $dirty)
}

# ---- Resumo -----------------------------------------------------------
$all = @($script:results)
$nPass = @($all | Where-Object { $_.status -eq 'PASS' }).Count
$nFail = @($all | Where-Object { $_.status -eq 'FAIL' }).Count
$nWarn = @($all | Where-Object { $_.status -eq 'WARN' }).Count
Write-Host ''
Write-Host ('Resumo: {0} aprovadas, {1} falhas, {2} avisos' -f $nPass, $nFail, $nWarn)

if ($WriteReport) {
    try {
        $reportPath = Join-Path $ProjectRoot 'reports\TEST_RESULTS.json'
        $obj = $null
        if (Test-Path -LiteralPath $reportPath -PathType Leaf) {
            try { $obj = (Read-TextUtf8 $reportPath) | ConvertFrom-Json }
            catch {
                $aside = Join-Path $ProjectRoot ('reports\TEST_RESULTS.corrupt-' + (Get-Date).ToString('yyyyMMdd_HHmmss') + '.json')
                Move-Item -LiteralPath $reportPath -Destination $aside
                Write-Warn ('TEST_RESULTS.json estava ilegivel; preservado como ' + $aside)
                $obj = $null
            }
        }
        $checks = @()
        foreach ($c in $all) { $checks += [ordered]@{ id = $c.id; status = $c.status; message = $c.message } }
        $run = [ordered]@{
            id              = 'validate-' + (Get-Date).ToString('yyyyMMdd-HHmmss')
            timestamp       = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
            source          = 'windows-validate.ps1'
            category        = 'static_validation'
            executed_on     = 'windows'
            environment     = ('PowerShell {0}; {1}' -f $PSVersionTable.PSVersion, [System.Environment]::OSVersion.VersionString)
            project_version = (Get-AvalonVersion $ProjectRoot)
            summary         = [ordered]@{ pass = $nPass; fail = $nFail; warn = $nWarn }
            checks          = $checks
        }
        $runs = @()
        if ($null -ne $obj -and (@($obj.PSObject.Properties.Name) -contains 'runs')) { $runs = @($obj.runs) }
        $runs = @($runs) + @($run)
        $runs = @($runs | Select-Object -Last 30)
        if ($null -eq $obj) { $obj = [pscustomobject]@{ schema_version = 1; runs = $runs } }
        elseif (@($obj.PSObject.Properties.Name) -contains 'runs') { $obj.runs = $runs }
        else { Add-Member -InputObject $obj -NotePropertyName 'runs' -NotePropertyValue $runs }
        $json = ConvertTo-Json -InputObject $obj -Depth 10
        Write-TextFileUtf8 $reportPath ($json + "`n")
        Write-Info ('Relatorio atualizado: ' + $reportPath)
    }
    catch { Write-Warn ('Nao foi possivel gravar o relatorio: ' + $_.Exception.Message) }
}

if ($nFail -gt 0) { Write-Fail 'VALIDACAO FALHOU.'; exit 1 }
Write-Ok 'Validacao concluida sem falhas.'
exit 0
