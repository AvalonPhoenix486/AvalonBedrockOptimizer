<#
.SYNOPSIS
  Aplica com seguranca um ZIP de atualizacao ao projeto, com TRANSACAO PERSISTENTE e recuperacao.
.DESCRIPTION
  Formato do ZIP (ver docs/ARCHITECTURE.md): UPDATE_MANIFEST.json (unico, ate 256 KB) + exatamente os arquivos listados.
  Tipos de atualizacao (campo "kind" do manifesto; padrao "normal"):
    normal          : docs/ src/ tests/ tools/ reports/sandbox/ README.md VERSION. Nao pode conter scripts, executaveis
                      nem os arquivos centrais da infraestrutura (scripts/, Setup.cmd, .gitignore, .gitattributes).
    infrastructure  : tambem pode alterar os arquivos centrais. Exige -AllowInfrastructure e -ExpectedSha256 (hash completo do chat).
  Fluxo: (1) copia o ZIP para uma area temporaria e verifica tudo (caminhos, manifesto, tipos, duplicatas, limites)
  -> (2) extrai e confere SHA-256 (e sintaxe/ASCII dos scripts, sem executa-los) -> (3) mostra o plano -> (4) confirma o
  SHA-256 do ZIP -> (5) cria a transacao em <Backups>\transactions\tx_* (plano, originais para rollback, backup
  "pre-update", journal) -> (6) aplica arquivo a arquivo, registrando cada operacao ANTES de faze-la -> (7) roda
  Validate.ps1 -> (8) se falhar, restaura os originais.
  A transacao fica FORA do projeto e sobrevive a queda do PowerShell ou do Windows: na proxima execucao o script
  recusa novas atualizacoes ate voce rodar  .\scripts\Apply-Update.ps1 -Recover  (que restaura o estado anterior,
  usando os arquivos de rollback ou, se faltarem, o backup pre-update). Nada da transacao e apagado antes de a
  conclusao ou a recuperacao ser confirmada.
  Atualizacao de INFRAESTRUTURA: antes do primeiro BEGIN, scripts\ inteiro e copiado para <tx>\scripts_old e conferido
  por SHA-256 (hashes no plan.json e em <tx>\scripts_old.sha256); copia incompleta ou divergente impede a atualizacao.
  Common.ps1 e Apply-Update.ps1 sao os ULTIMOS a serem trocados, e todo arquivo e gravado por temporario + troca
  (nunca fica truncado). Se scripts\ ficar inutilizavel, a recuperacao roda DIRETO do snapshot:
    powershell -NoProfile -ExecutionPolicy Bypass -File "<tx>\scripts_old\Apply-Update.ps1" -Recover -ProjectRoot "<projeto>" -BackupRoot "<backups>"
  (a partir de scripts_old o -ProjectRoot e obrigatorio e o snapshot e reverificado antes de carregar qualquer codigo dele).
  Codigos de saida: 0 sucesso; 1 rejeitado/erro SEM alterar o projeto; 2 falhou apos alterar (rollback concluido);
  3 rollback incompleto (siga as instrucoes na tela).
.PARAMETER ExpectedSha256
  SHA-256 completo do ZIP informado por outro canal (o chat com o Claude). Sem ele, o script pede os 8 primeiros
  caracteres. O hash dentro do ZIP NAO autentica a origem do pacote.
.PARAMETER DryRun
  Apenas verifica e mostra o plano; nao cria transacao nem altera nada.
.PARAMETER Recover
  Recupera transacoes incompletas (restaura o estado anterior).
.EXAMPLE
  .\scripts\Apply-Update.ps1 -UpdateZip C:\Users\voce\Downloads\Avalon_update.zip -DryRun
.EXAMPLE
  .\scripts\Apply-Update.ps1 -UpdateZip C:\Users\voce\Downloads\Avalon_update.zip -ExpectedSha256 <sha256-do-chat>
.EXAMPLE
  .\scripts\Apply-Update.ps1 -Recover
#>
[CmdletBinding(DefaultParameterSetName = 'Apply')]
param(
    [Parameter(ParameterSetName = 'Apply', Mandatory = $true)][string]$UpdateZip,
    [Parameter(ParameterSetName = 'Recover', Mandatory = $true)][switch]$Recover,
    [Parameter(ParameterSetName = 'Apply')][switch]$DryRun,
    [Parameter(ParameterSetName = 'Apply')][switch]$AllowInfrastructure,
    [Parameter(ParameterSetName = 'Apply')][string]$ExpectedSha256 = '',
    [string]$ProjectRoot = '',
    [string]$BackupRoot = ''
)

$ErrorActionPreference = 'Stop'
if ((Split-Path -Leaf $PSScriptRoot) -ieq 'scripts_old') {
    # Execucao a partir do snapshot de uma transacao (recuperacao independente de scripts\). Antes de carregar QUALQUER
    # codigo daqui, o snapshot precisa estar completo e integro (confere <tx>\scripts_old.sha256; so .NET, sem Common.ps1).
    $snapProblems = New-Object System.Collections.ArrayList
    if ($PSCmdlet.ParameterSetName -ne 'Recover') { [void]$snapProblems.Add('scripts_old so pode ser usado com -Recover') }
    if (-not $ProjectRoot) { [void]$snapProblems.Add('informe -ProjectRoot (a raiz do projeto nao pode ser deduzida a partir de scripts_old)') }
    $sumFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts_old.sha256'
    $listed = @{}
    if (-not [System.IO.File]::Exists($sumFile)) { [void]$snapProblems.Add('scripts_old.sha256 ausente: snapshot nao verificavel') }
    else {
        foreach ($sl in [System.IO.File]::ReadAllLines($sumFile)) {
            if (-not $sl.Trim()) { continue }
            if (-not ($sl -match '^([0-9a-f]{64}) \*(.+)$')) { [void]$snapProblems.Add('linha invalida em scripts_old.sha256'); continue }
            $wantHash = $Matches[1]
            $relName = $Matches[2]
            $listed[$relName.ToLowerInvariant()] = $true
            $fp = Join-Path $PSScriptRoot ($relName.Replace('/', '\'))
            if (-not [System.IO.File]::Exists($fp)) { [void]$snapProblems.Add('snapshot incompleto, ausente: ' + $relName); continue }
            $shaAlg = [System.Security.Cryptography.SHA256]::Create()
            $fsIn = [System.IO.File]::OpenRead($fp)
            try { $gotHash = ([System.BitConverter]::ToString($shaAlg.ComputeHash($fsIn))).Replace('-', '').ToLowerInvariant() }
            finally { $fsIn.Dispose(); $shaAlg.Dispose() }
            if ($gotHash -ne $wantHash) { [void]$snapProblems.Add('snapshot com SHA-256 divergente: ' + $relName) }
        }
        foreach ($ef in [System.IO.Directory]::GetFiles($PSScriptRoot, '*', [System.IO.SearchOption]::AllDirectories)) {
            $er = $ef.Substring($PSScriptRoot.Length + 1).Replace('\', '/')
            if (-not $listed.ContainsKey($er.ToLowerInvariant())) { [void]$snapProblems.Add('arquivo extra no snapshot: ' + $er) }
        }
    }
    if ($snapProblems.Count -gt 0) {
        foreach ($sp in $snapProblems) { Write-Host ('[ERRO]  ' + $sp) -ForegroundColor Red }
        Write-Host '[ERRO]  Recuperacao a partir de scripts_old RECUSADA. Use o fallback manual impresso pela atualizacao (docs/ARCHITECTURE.md).' -ForegroundColor Red
        exit 1
    }
}
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
$ProjectRoot = (Resolve-FullPath $ProjectRoot).TrimEnd('\')

$ManifestName = 'UPDATE_MANIFEST.json'
$MaxEntries = 2000
$MaxTotalBytes = 209715200
$MaxZipBytes = 104857600
$MaxManifestBytes = 262144

$script:Outcome = 'rejeitado'
$script:UpdateId = '(desconhecido)'
$script:ZipSha = ''
$script:ZipName = ''
$script:Changed = 0
$script:BackupRootResolved = $null

# ---------------------------------------------------------------------
# Regras de caminho (espelhadas em tools/make_update.py; mantenha as duas iguais)
# ---------------------------------------------------------------------
function Get-UpdatePathClass {
    # 'normal', 'infra' ou $null (nunca permitido: .git, reports/TEST_RESULTS.json e tudo fora da lista).
    param([string]$RelPath)
    $n = $RelPath.ToLowerInvariant()
    foreach ($r in @('docs/', 'src/', 'tests/', 'tools/', 'reports/sandbox/')) { if ($n.StartsWith($r)) { return 'normal' } }
    if ($n -eq 'readme.md' -or $n -eq 'version') { return 'normal' }
    if ($n.StartsWith('scripts/')) { return 'infra' }
    foreach ($f in @('setup.cmd', '.gitignore', '.gitattributes')) { if ($n -eq $f) { return 'infra' } }
    return $null
}

function Test-ExecutableExtension {
    param([string]$RelPath)
    $ext = [System.IO.Path]::GetExtension($RelPath).ToLowerInvariant()
    return (@('.ps1', '.psm1', '.psd1', '.bat', '.cmd', '.exe', '.dll', '.com', '.scr', '.vbs', '.vbe', '.wsf', '.msi', '.lnk', '.reg', '.jar', '.hta') -contains $ext)
}

function Test-StagedScript {
    # Verificacao ESTATICA (nada e executado): somente ASCII e, para .ps1, sintaxe valida pelo parser do PowerShell.
    param([string]$Path, [string]$Rel)
    foreach ($b in [System.IO.File]::ReadAllBytes($Path)) {
        if ($b -gt 127) { return ('{0}: contem bytes nao-ASCII' -f $Rel) }
    }
    if ($Rel.ToLowerInvariant().EndsWith('.ps1')) {
        $tokens = $null
        $errs = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errs)
        if ($null -ne $errs -and @($errs).Count -gt 0) { return ('{0}: erro de sintaxe: {1}' -f $Rel, @($errs)[0].Message) }
    }
    return $null
}

function Test-JsonInt { param($V) return (($V -is [int]) -or ($V -is [long])) }

function Get-JsonField {
    param($Obj, [string]$Name)
    if (($null -ne $Obj) -and (@($Obj.PSObject.Properties.Name) -contains $Name)) { return [string]$Obj.$Name }
    return ''
}

function Add-UpdateLog {
    param([string]$BackupRoot, [string]$UpdateId, [string]$ZipName, [string]$ZipSha, [string]$Result, [int]$Changed)
    try {
        $fields = @((Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz'), $UpdateId, $ZipName, $ZipSha, $Result, [string]$Changed)
        Add-CsvLogLine (Join-Path $BackupRoot 'updates.csv') 'timestamp,update_id,zip,zip_sha256,result,files_changed' $fields
    }
    catch { Write-Warn ('Nao foi possivel registrar em updates.csv: ' + $_.Exception.Message) }
}

function Confirm-ZipHash {
    # Autenticacao de origem fora do ZIP: o SHA-256 do arquivo deve coincidir com o informado pelo Claude no chat.
    param([string]$ZipSha, [string]$Expected)
    if ($Expected) {
        if ($Expected.Trim().ToLowerInvariant() -ne $ZipSha) { throw ('SHA-256 do ZIP ({0}) difere do informado em -ExpectedSha256.' -f $ZipSha) }
        Write-Ok 'SHA-256 do ZIP confere com o informado.'
        return
    }
    Write-Host ''
    Write-Host ('SHA-256 do ZIP: ' + $ZipSha)
    $ans = $null
    try { $ans = Read-Host 'Digite os 8 primeiros caracteres do SHA-256 informado pelo Claude no chat para confirmar (Enter cancela)' }
    catch { throw 'Sem entrada interativa: informe -ExpectedSha256 <sha256 completo do chat>.' }
    if ((-not $ans) -or ($ans.Trim().ToLowerInvariant() -ne $ZipSha.Substring(0, 8))) { throw 'Confirmacao do SHA-256 ausente ou incorreta: atualizacao cancelada.' }
    Write-Ok 'SHA-256 confirmado.'
}

# ---------------------------------------------------------------------
# Transacao: estado, destinos seguros, diretorios, rollback
# ---------------------------------------------------------------------
function Update-TxState {
    # Mescla campos em state.json (gravacao atomica). Cada mudanca de fase passa por aqui.
    param([string]$TxDir, [hashtable]$Fields)
    $path = Join-Path $TxDir 'state.json'
    $o = [ordered]@{}
    $cur = Read-JsonFile $path
    if ($null -ne $cur) { foreach ($p in $cur.PSObject.Properties) { $o[$p.Name] = $p.Value } }
    foreach ($k in $Fields.Keys) { $o[[string]$k] = $Fields[$k] }
    $o['updated'] = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
    Write-JsonAtomic $path $o
}

function Assert-DestSafe {
    # Revalidado imediatamente antes de CADA escrita (reduz a janela de corrida com links/juncoes).
    param([string]$Root, [string]$Dest, [string]$Rel)
    if ((-not (Test-PathInside $Dest $Root)) -or $Dest.Equals($Root, [System.StringComparison]::OrdinalIgnoreCase)) { throw ('Destino fora do projeto: ' + $Rel) }
    if (-not (Test-NoReparseInPath $Root $Dest)) { throw ('Destino passa por link/juncao (recusado): ' + $Rel) }
    if ([System.IO.Directory]::Exists($Dest)) { throw ('O destino e uma pasta, nao um arquivo: ' + $Rel) }
    $cur = Split-Path -Parent $Dest
    while ($cur.Length -gt $Root.Length) {
        if ([System.IO.File]::Exists($cur)) { throw ('Um componente do caminho de destino e um arquivo: ' + $cur) }
        $cur = Split-Path -Parent $cur
    }
}

function New-DirsJournaled {
    # Cria as pastas que faltam ate o destino, registrando cada uma no journal antes (para o rollback remove-las).
    param([string]$Dest, [string]$Root, [string]$Journal)
    $missing = New-Object System.Collections.ArrayList
    $cur = Split-Path -Parent $Dest
    while (($cur.Length -gt $Root.Length) -and (-not [System.IO.Directory]::Exists($cur))) {
        [void]$missing.Insert(0, $cur)
        $cur = Split-Path -Parent $cur
    }
    foreach ($d in $missing) {
        Add-JournalLine $Journal ("MKDIR`t" + (Get-RelativePath $Root $d))
        [void][System.IO.Directory]::CreateDirectory($d)
    }
}

function Save-Preserved {
    # Antes de sobrescrever/remover algo que o rollback nao reconhece, guarda uma copia (nada do usuario se perde).
    param([string]$TxDir, [string]$Rel, [string]$Dest)
    $dir = Get-SafeSubDir $TxDir 'preserved'
    $name = [guid]::NewGuid().ToString('N').Substring(0, 8) + '_' + $Rel.Replace('/', '__')
    [System.IO.File]::Copy($Dest, (Join-Path $dir $name), $false)
}

function Copy-FileDurable {
    # Copia $Src para $Dst (que nao pode existir) forcando o flush em disco antes de fechar.
    param([string]$Src, [string]$Dst)
    $in = New-Object System.IO.FileStream($Src, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    try {
        $out = New-Object System.IO.FileStream($Dst, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        try { $in.CopyTo($out); $out.Flush($true) } finally { $out.Dispose() }
    }
    finally { $in.Dispose() }
}

function Copy-FileAtomic {
    # Grava $Dest com o conteudo de $Src sem nunca deixa-lo truncado: copia para <Dest>.avalon_tmp_<id> (na mesma pasta),
    # confere o SHA-256, e troca. Os nomes temporarios vao ao journal ANTES de serem criados: o rollback apaga o
    # temporario proprio que sobrar; a copia <Dest>.bak_<id> NUNCA e apagada por queda (so apos conferir o resultado).
    param([string]$Src, [string]$Dest, [string]$ExpectedHash, [string]$Journal, [string]$Root)
    $id = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $tmp = $Dest + '.avalon_tmp_' + $id
    Add-JournalLine $Journal ("TMP`t" + (Get-RelativePath $Root $tmp))
    Copy-FileDurable $Src $tmp
    if ((Get-FileSha256 $tmp) -ne $ExpectedHash) {
        try { [System.IO.File]::Delete($tmp) } catch { }
        throw ('Copia temporaria nao confere com o SHA-256 esperado: ' + (Get-RelativePath $Root $Dest))
    }
    Invoke-FaultPoint 'replace_after_tmp'
    if (-not [System.IO.File]::Exists($Dest)) {
        [System.IO.File]::Move($tmp, $Dest)
        Invoke-FaultPoint 'replace_after_swap'
        return
    }
    # File.Replace exige um caminho de backup valido no Windows PowerShell 5.1 (mesma regra de Write-JsonAtomic).
    $bak = $Dest + '.bak_' + $id
    Add-JournalLine $Journal ("BAK`t" + (Get-RelativePath $Root $bak))
    [System.IO.File]::Replace($tmp, $Dest, $bak)
    Invoke-FaultPoint 'replace_after_swap'
    if ((Get-FileSha256 $Dest) -ne $ExpectedHash) { throw ('Gravacao de {0} nao confere; a copia anterior esta preservada em {1}' -f $Dest, $bak) }
    try { [System.IO.File]::Delete($bak) }
    catch { Write-Warn ('Nao foi possivel apagar a copia temporaria (pode apaga-la): ' + $bak) }
}

function New-ScriptsSnapshot {
    # Copia scripts\ INTEIRO (recursivo, sem links) para <tx>\scripts_old e devolve as entradas {rel, sha256, bytes}
    # (hash calculado na ORIGEM). Nao confere o resultado: quem chama usa Test-ScriptsSnapshot.
    param([string]$TxDir, [string]$Root)
    $srcRoot = Join-Path $Root 'scripts'
    Assert-NotReparse $srcRoot 'A pasta scripts'
    $dstRoot = Join-Path $TxDir 'scripts_old'
    if ([System.IO.Directory]::Exists($dstRoot) -or [System.IO.File]::Exists($dstRoot)) { throw 'scripts_old ja existe nesta transacao (recusado).' }
    [void][System.IO.Directory]::CreateDirectory($dstRoot)
    $entries = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push($srcRoot)
    while ($stack.Count -gt 0) {
        $d = [string]$stack.Pop()
        foreach ($sub in [System.IO.Directory]::GetDirectories($d)) {
            if (Test-IsReparse $sub) { throw ('Link/juncao dentro de scripts\ (snapshot recusado): ' + $sub) }
            $stack.Push($sub)
        }
        foreach ($f in [System.IO.Directory]::GetFiles($d)) {
            if (Test-IsReparse $f) { throw ('Link dentro de scripts\ (snapshot recusado): ' + $f) }
            $rel = Get-RelativePath $srcRoot $f
            $dst = Join-Path $dstRoot ($rel.Replace('/', '\'))
            $dstDir = Split-Path -Parent $dst
            if (-not [System.IO.Directory]::Exists($dstDir)) { [void][System.IO.Directory]::CreateDirectory($dstDir) }
            $h = Get-FileSha256 $f
            Copy-FileDurable $f $dst
            [void]$entries.Add([pscustomobject]@{ rel = $rel; sha256 = $h; bytes = (New-Object System.IO.FileInfo($f)).Length })
            Invoke-FaultPoint 'snapshot_file' $dst
            Invoke-FaultPoint 'snapshot_after_file'
        }
    }
    return @($entries | Sort-Object { $_.rel })
}

function Test-ScriptsSnapshot {
    # '' se o snapshot esta COMPLETO e INTEGRO (todo arquivo listado existe com o tamanho e o SHA-256 registrados e nao ha
    # arquivos a mais); caso contrario, texto com os problemas. Uma copia parcial nunca e um recuperador valido.
    param([string]$TxDir, $Entries)
    $problems = New-Object System.Collections.ArrayList
    $dstRoot = Join-Path $TxDir 'scripts_old'
    if (-not [System.IO.Directory]::Exists($dstRoot)) { return 'snapshot incompleto: pasta scripts_old ausente' }
    $list = @($Entries)
    if ($list.Count -eq 0) { return 'snapshot incompleto: nenhum arquivo registrado' }
    $need = @{}
    foreach ($e in $list) {
        $rel = [string]$e.rel
        $reason = Test-SafeRelativePath $rel
        if ($reason) { [void]$problems.Add(('caminho invalido no snapshot ({0}): {1}' -f $rel, $reason)); continue }
        $need[$rel.ToLowerInvariant()] = $true
        $p = Join-Path $dstRoot ($rel.Replace('/', '\'))
        if (-not [System.IO.File]::Exists($p)) { [void]$problems.Add('snapshot incompleto, arquivo ausente: ' + $rel); continue }
        if ((New-Object System.IO.FileInfo($p)).Length -ne [long]$e.bytes) { [void]$problems.Add('snapshot divergente (tamanho): ' + $rel); continue }
        if ((Get-FileSha256 $p) -ne [string]$e.sha256) { [void]$problems.Add('snapshot divergente (SHA-256): ' + $rel) }
    }
    foreach ($f in [System.IO.Directory]::GetFiles($dstRoot, '*', [System.IO.SearchOption]::AllDirectories)) {
        $rel = Get-RelativePath $dstRoot $f
        if (-not $need.ContainsKey($rel.ToLowerInvariant())) { [void]$problems.Add('snapshot com arquivo extra: ' + $rel) }
    }
    return (@($problems) -join '; ')
}

function Write-SnapshotSums {
    # <tx>\scripts_old.sha256 (formato "<sha256> *<caminho>", LF): permite conferir o snapshot SEM nenhum script do projeto.
    param([string]$TxDir, $Entries)
    $sb = New-Object System.Text.StringBuilder
    foreach ($e in @($Entries)) { [void]$sb.Append(([string]$e.sha256) + ' *' + ([string]$e.rel) + "`n") }
    [System.IO.File]::WriteAllText((Join-Path $TxDir 'scripts_old.sha256'), $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
}

function Get-RollbackSource {
    # Caminho de um arquivo cujo SHA-256 e o do original: primeiro o rollback preservado; se faltar ou estiver
    # corrompido, extrai do backup pre-update (conferindo o hash do backup e o do arquivo).
    param([string]$TxDir, $FileEntry, $State)
    $rel = [string]$FileEntry.rel
    $before = [string]$FileEntry.before
    $rb = [string]$FileEntry.rollback
    if ($rb) {
        $p = Join-Path $TxDir ($rb.Replace('/', '\'))
        if ([System.IO.File]::Exists($p) -and ((Get-FileSha256 $p) -eq $before)) { return $p }
    }
    $bp = Get-JsonField $State 'backup_path'
    $bs = Get-JsonField $State 'backup_sha256'
    if ((-not $bp) -or (-not [System.IO.File]::Exists($bp))) { throw 'rollback ausente/corrompido e backup pre-update indisponivel' }
    if ((Get-FileSha256 $bp) -ne $bs) { throw 'rollback corrompido e o backup pre-update nao confere com o SHA-256 registrado' }
    $z = [System.IO.Compression.ZipFile]::OpenRead($bp)
    try {
        $ent = $z.Entries | Where-Object { $_.FullName -ieq $rel } | Select-Object -First 1
        if ($null -eq $ent) { throw 'arquivo nao encontrado no backup pre-update' }
        $tmp = Get-SafeSubDir $TxDir 'fromzip'
        $dst = Join-Path $tmp ([guid]::NewGuid().ToString('N'))
        $h = Export-ZipEntryToFile $ent $dst $ent.Length
        if ($h -ne $before) { throw 'arquivo do backup pre-update difere do original registrado' }
        return $dst
    }
    finally { $z.Dispose() }
}

function Invoke-TxRollback {
    # Restaura o estado anterior. IDEMPOTENTE (pode ser repetido apos queda). So mexe em arquivos cujo BEGIN esta no
    # journal (isto e, que esta transacao comecou a alterar). Devolve Ok, Touched e Failures.
    param([string]$TxDir, [string]$Root)
    $failures = New-Object System.Collections.ArrayList
    $journalFile = Join-Path $TxDir 'journal.log'
    $began = @{}
    $mkdirs = New-Object System.Collections.ArrayList
    $tmps = New-Object System.Collections.ArrayList
    $baks = New-Object System.Collections.ArrayList
    foreach ($l in @(Read-JournalLines $journalFile)) {
        $f = $l.Split("`t")
        if ($f.Count -lt 2) { continue }
        if ($f[0] -eq 'BEGIN') { $began[$f[1]] = $true }
        elseif ($f[0] -eq 'MKDIR') { [void]$mkdirs.Add($f[1]) }
        elseif ($f[0] -eq 'TMP') { [void]$tmps.Add($f[1]) }
        elseif ($f[0] -eq 'BAK') { [void]$baks.Add($f[1]) }
    }
    $plan = Read-JsonFile (Join-Path $TxDir 'plan.json')
    if ($null -eq $plan) {
        if ($began.Count -gt 0) { [void]$failures.Add('plan.json ausente ou corrompido, mas o journal registra alteracoes') }
        return [pscustomobject]@{ Ok = ($failures.Count -eq 0); Touched = ($began.Count -gt 0); Failures = @($failures) }
    }
    $planRoot = (Resolve-FullPath (Get-JsonField $plan 'project_root')).TrimEnd('\')
    if ($planRoot -ine $Root) {
        [void]$failures.Add('a transacao pertence a outro projeto: ' + $planRoot)
        return [pscustomobject]@{ Ok = $false; Touched = $true; Failures = @($failures) }
    }
    $state = Read-JsonFile (Join-Path $TxDir 'state.json')
    $files = @($plan.files)
    for ($i = $files.Count - 1; $i -ge 0; $i--) {
        $f = $files[$i]
        $rel = [string]$f.rel
        if (-not $began.ContainsKey($rel)) { continue }
        try {
            Invoke-FaultPoint 'rollback_file'
            $reason = Test-SafeRelativePath $rel
            if ($reason) { throw ('caminho inseguro no plano: ' + $reason) }
            $dest = Resolve-FullPath (Join-Path $Root ($rel.Replace('/', '\')))
            Assert-DestSafe $Root $dest $rel
            $cur = ''
            if ([System.IO.File]::Exists($dest)) { $cur = Get-FileSha256 $dest }
            $expectedHash = [string]$f.expected
            if ([string]$f.action -eq 'NOVO') {
                if ($cur -ne '') {
                    if ($cur -ne $expectedHash) { Save-Preserved $TxDir $rel $dest }
                    [System.IO.File]::Delete($dest)
                }
            }
            else {
                $before = [string]$f.before
                if ($cur -ne $before) {
                    if (($cur -ne '') -and ($cur -ne $expectedHash)) { Save-Preserved $TxDir $rel $dest }
                    $src = Get-RollbackSource $TxDir $f $state
                    Assert-DestSafe $Root $dest $rel
                    Copy-FileAtomic $src $dest $before $journalFile $Root
                    if ((Get-FileSha256 $dest) -ne $before) { throw 'SHA-256 apos restaurar difere do original' }
                }
            }
            Add-JournalLine $journalFile ("RB`t" + $rel)
            Invoke-FaultPoint 'rollback_after_file'
        }
        catch { [void]$failures.Add(('{0}: {1}' -f $rel, $_.Exception.Message)) }
    }
    # Temporarios proprios (<arquivo>.avalon_tmp_<id>, registrados no journal) que sobraram de uma queda: removidos.
    # Copias <arquivo>.bak_<id> NUNCA sao apagadas aqui: ficam preservadas e sao apenas avisadas.
    foreach ($t in $tmps) {
        try {
            $tp = Resolve-FullPath (Join-Path $Root (([string]$t).Replace('/', '\')))
            if (([System.IO.Path]::GetFileName($tp) -like '*.avalon_tmp_*') -and (Test-PathInside $tp $Root) -and [System.IO.File]::Exists($tp) -and (-not (Test-IsReparse $tp))) {
                Assert-DestSafe $Root $tp ([string]$t)
                [System.IO.File]::Delete($tp)
            }
        }
        catch { Write-Warn ('Nao foi possivel remover o temporario da atualizacao {0}: {1}' -f $t, $_.Exception.Message) }
    }
    foreach ($b in $baks) {
        $bp2 = Join-Path $Root (([string]$b).Replace('/', '\'))
        if ([System.IO.File]::Exists($bp2)) { Write-Warn ('Copia .bak_ preservada (nao foi apagada): ' + $b) }
    }
    # Pastas criadas pela atualizacao: removidas se vazias (nunca recursivamente).
    for ($i = $mkdirs.Count - 1; $i -ge 0; $i--) {
        try {
            $d = Resolve-FullPath (Join-Path $Root (([string]$mkdirs[$i]).Replace('/', '\')))
            if ((Test-PathInside $d $Root) -and [System.IO.Directory]::Exists($d) -and (-not (Test-IsReparse $d))) { [System.IO.Directory]::Delete($d, $false) }
        }
        catch { }
    }
    return [pscustomobject]@{ Ok = ($failures.Count -eq 0); Touched = ($began.Count -gt 0); Failures = @($failures) }
}

function Remove-TxNewDir {
    param([string]$TxDir)
    try { [void](Remove-OwnedTree (Join-Path $TxDir 'new') $TxDir 'new') } catch { }
}

function Show-ManualRecovery {
    param([string]$TxDir)
    $st = Read-JsonFile (Join-Path $TxDir 'state.json')
    $bp = Get-JsonField $st 'backup_path'
    Write-Fail ('Transacao preservada em: ' + $TxDir)
    $plan = Read-JsonFile (Join-Path $TxDir 'plan.json')
    $hasSnap = (($null -ne $plan) -and (@($plan.PSObject.Properties.Name) -contains 'scripts_snapshot'))
    if ($hasSnap) {
        $why = Test-ScriptsSnapshot $TxDir @($plan.scripts_snapshot)
        $backups = Split-Path -Parent (Split-Path -Parent $TxDir)
        if (-not $why) {
            Write-Fail 'RECUPERACAO INDEPENDENTE (usa os scripts preservados da transacao, nao os de scripts\):'
            Write-Fail ('  powershell -NoProfile -ExecutionPolicy Bypass -File "{0}" -Recover -ProjectRoot "{1}" -BackupRoot "{2}"' -f (Join-Path $TxDir 'scripts_old\Apply-Update.ps1'), $ProjectRoot, $backups)
        }
        else {
            Write-Fail ('O snapshot scripts_old NAO e confiavel e nao deve ser usado como recuperador: ' + $why)
        }
        Write-Fail 'FALLBACK MANUAL (sem depender dos scripts de scripts\): 1) confira scripts_old com a lista de hashes; 2) copie scripts_old sobre scripts\; 3) rode -Recover:'
        Write-Fail ('  Get-ChildItem -LiteralPath "{0}" -Recurse -File | Get-FileHash -Algorithm SHA256   (compare com "{1}")' -f (Join-Path $TxDir 'scripts_old'), (Join-Path $TxDir 'scripts_old.sha256'))
        Write-Fail ('  Copy-Item -Path "{0}\*" -Destination "{1}\scripts" -Recurse -Force' -f (Join-Path $TxDir 'scripts_old'), $ProjectRoot)
        Write-Fail ('  powershell -NoProfile -ExecutionPolicy Bypass -File "{0}\scripts\Apply-Update.ps1" -Recover' -f $ProjectRoot)
    }
    if ($bp) {
        Write-Fail 'Recuperacao manual a partir do backup pre-update (nada e sobrescrito):'
        Write-Fail ('  .\scripts\Restore.ps1 -Backup "{0}" -Destination C:\Dev\Avalon_recuperado' -f $bp)
        Write-Fail ('  Se Restore.ps1 tambem estiver inutilizavel: Expand-Archive -LiteralPath "{0}" -DestinationPath C:\Dev\Avalon_recuperado   (SHA-256 esperado do ZIP: {1})' -f $bp, (Get-JsonField $st 'backup_sha256'))
        Write-Fail '  Depois compare a pasta recuperada com o projeto e copie os arquivos necessarios (scripts\ da pasta recuperada servem para repor scripts\). Rode -Recover novamente se quiser tentar de novo.'
    }
}

function Complete-Rollback {
    # Rollback apos falha DURANTE a aplicacao. Devolve 2 (revertido) ou 3 (incompleto).
    param([string]$TxDir, [string]$Why)
    Update-TxState $TxDir @{ status = 'rolling_back'; message = $Why }
    $r = Invoke-TxRollback $TxDir $ProjectRoot
    if ($r.Ok) {
        $final = 'rolled_back'
        if (-not $r.Touched) { $final = 'discarded' }
        Update-TxState $TxDir @{ status = $final; message = $Why }
        Remove-TxNewDir $TxDir
        Write-Ok 'Rollback concluido: o projeto voltou ao estado anterior. O backup pre-update tambem esta preservado.'
        return 2
    }
    Update-TxState $TxDir @{ status = 'rollback_failed'; message = (@($r.Failures) -join ' | ') }
    foreach ($x in $r.Failures) { Write-Fail ('Rollback falhou: ' + $x) }
    Write-Fail 'ROLLBACK INCOMPLETO. O estado da transacao foi preservado.'
    Show-ManualRecovery $TxDir
    return 3
}

# ---------------------------------------------------------------------
# Recuperacao (-Recover)
# ---------------------------------------------------------------------
function Invoke-RecoverFlow {
    $lock = $null
    try {
        Assert-NotReparse $ProjectRoot 'A raiz do projeto'
        $br = Get-BackupRoot $ProjectRoot $BackupRoot
        $script:BackupRootResolved = $br
        $script:UpdateId = '(recuperacao)'
        $txRoot = Get-SafeSubDir $br 'transactions'
        $lock = Get-ExclusiveLock (Join-Path $txRoot '.lock')
        $inc = @(Get-IncompleteTransactions $br)
        if ($inc.Count -eq 0) {
            Write-Ok 'Nenhuma transacao incompleta.'
            $script:Outcome = 'sem-transacoes'
            return 0
        }
        $worst = 0
        foreach ($t in $inc) {
            $st = Read-JsonFile (Join-Path $t.Dir 'state.json')
            Write-Info ('Recuperando {0} (estado: {1}; atualizacao: {2}; ultima mudanca: {3})' -f $t.Id, $t.Status, (Get-JsonField $st 'update_id'), $t.Updated)
            Update-TxState $t.Dir @{ id = $t.Id; status = 'rolling_back'; message = 'recuperacao iniciada' }
            $r = Invoke-TxRollback $t.Dir $ProjectRoot
            if ($r.Ok) {
                $final = 'rolled_back'
                if (-not $r.Touched) { $final = 'discarded' }
                Update-TxState $t.Dir @{ status = $final; message = 'recuperado' }
                Remove-TxNewDir $t.Dir
                if ($r.Touched) { Write-Ok ('{0}: estado anterior restaurado.' -f $t.Id) }
                else { Write-Ok ('{0}: o projeto nao havia sido alterado; transacao descartada.' -f $t.Id) }
            }
            else {
                Update-TxState $t.Dir @{ status = 'rollback_failed'; message = (@($r.Failures) -join ' | ') }
                foreach ($x in $r.Failures) { Write-Fail ('{0}: {1}' -f $t.Id, $x) }
                Show-ManualRecovery $t.Dir
                $worst = 3
            }
        }
        if ($worst -eq 0) { $script:Outcome = 'recuperado' } else { $script:Outcome = 'recuperacao-falhou' }
        return $worst
    }
    catch {
        Write-Fail $_.Exception.Message
        $script:Outcome = 'recuperacao-falhou'
        return 3
    }
    finally { if ($null -ne $lock) { $lock.Dispose() } }
}

# ---------------------------------------------------------------------
# Aplicacao
# ---------------------------------------------------------------------
function Invoke-ApplyFlow {
    $zip = $null
    $lock = $null
    $txDir = $null
    $snapDir = $null
    $stagingRoot = $null
    $applyStarted = $false
    try {
        Assert-NotReparse $ProjectRoot 'A raiz do projeto'
        $br = Get-BackupRoot $ProjectRoot $BackupRoot
        $script:BackupRootResolved = $br
        $txRoot = Get-SafeSubDir $br 'transactions'
        $stagingRoot = Get-SafeSubDir $br 'staging'

        # ---- 1. Copia do ZIP para area temporaria (evita troca do arquivo entre verificacao e uso) ----
        $zipFull = Resolve-FullPath $UpdateZip
        if (-not [System.IO.File]::Exists($zipFull)) { throw ('ZIP de atualizacao nao encontrado: ' + $zipFull) }
        $zipLen = (New-Object System.IO.FileInfo($zipFull)).Length
        $script:ZipName = [System.IO.Path]::GetFileName($zipFull)
        if ($zipLen -eq 0) { throw 'ZIP vazio.' }
        if ($zipLen -gt $MaxZipBytes) { throw 'ZIP maior que o limite de 100 MB.' }
        if (Test-PathInside $zipFull $ProjectRoot) { Write-Warn 'O ZIP de atualizacao esta dentro da pasta do projeto; prefira guarda-lo fora (ex.: Downloads).' }
        $snapDir = Join-Path $stagingRoot ('upd_' + (Get-Date).ToString('yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0, 6))
        [void][System.IO.Directory]::CreateDirectory($snapDir)
        $snapZip = Join-Path $snapDir 'update.zip'
        [System.IO.File]::Copy($zipFull, $snapZip, $false)
        $script:ZipSha = Get-FileSha256 $snapZip
        Write-Info ('Atualizacao: {0} ({1} bytes)' -f $script:ZipName, $zipLen)
        Write-Info ('SHA-256    : ' + $script:ZipSha)
        if ($ExpectedSha256) {
            if ($ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$') { throw '-ExpectedSha256 deve ter 64 caracteres hexadecimais.' }
            Confirm-ZipHash $script:ZipSha $ExpectedSha256
        }

        # ---- 2. Verificacao estrutural do ZIP (nenhuma escrita no projeto) ----
        try { $zip = [System.IO.Compression.ZipFile]::OpenRead($snapZip) }
        catch { throw ('Nao foi possivel abrir o ZIP (corrompido?): ' + $_.Exception.Message) }
        $entries = @{}
        $names = New-Object System.Collections.ArrayList
        $manifestEntry = $null
        $total = 0L
        $nEntries = 0
        foreach ($e in $zip.Entries) {
            $nEntries++
            if ($nEntries -gt $MaxEntries) { throw ('ZIP com entradas demais (limite {0}).' -f $MaxEntries) }
            $name = $e.FullName
            if ($name.Contains('\')) { throw ("Entrada com barra invertida rejeitada: '{0}'" -f $name) }
            if ($name.EndsWith('/')) {
                if ($e.Length -ne 0) { throw ('Entrada de diretorio com conteudo: ' + $name) }
                continue
            }
            $lk = Test-ZipEntryLink $e
            if ($lk) { throw ("Entrada rejeitada '{0}': {1}" -f $name, $lk) }
            if ($name -ieq $ManifestName) {
                if ($name -cne $ManifestName) { throw ("Nome do manifesto com maiusculas/minusculas incorretas: '{0}'" -f $name) }
                if ($null -ne $manifestEntry) { throw ('Manifesto duplicado no ZIP: ' + $ManifestName) }
                $manifestEntry = $e
                continue
            }
            $reason = Test-SafeRelativePath $name
            if ($reason) { throw ("Entrada rejeitada '{0}': {1}" -f $name, $reason) }
            if ($null -eq (Get-UpdatePathClass $name)) { throw ("Entrada rejeitada '{0}': caminho fora da lista permitida" -f $name) }
            $total += $e.Length
            if ($total -gt $MaxTotalBytes) { throw 'Conteudo descompactado maior que o limite de 200 MB.' }
            [void]$names.Add($name)
            if (-not $entries.ContainsKey($name)) { $entries[$name] = $e }
        }
        if ($null -eq $manifestEntry) { throw ('ZIP sem ' + $ManifestName + ': nao e uma atualizacao valida.') }
        if ($names.Count -eq 0) { throw 'ZIP sem arquivos para aplicar.' }
        $coll = @(Test-PathCollisions @($names))
        if ($coll.Count -gt 0) { throw ('ZIP rejeitado: ' + ($coll -join '; ')) }
        if ($manifestEntry.Length -gt $MaxManifestBytes) { throw ('Manifesto maior que o limite de {0} bytes.' -f $MaxManifestBytes) }

        # ---- 2b. Manifesto: estrutura e tipos ----
        $mText = (Read-ZipEntryText $manifestEntry $MaxManifestBytes).TrimStart([char]0xFEFF)
        $m = $null
        try { $m = $mText | ConvertFrom-Json } catch { throw ('Manifesto de atualizacao invalido (JSON): ' + $_.Exception.Message) }
        if ($m -isnot [System.Management.Automation.PSCustomObject]) { throw 'Manifesto: a raiz deve ser um objeto JSON.' }
        $allowedTop = @('schema_version', 'update_id', 'kind', 'description', 'requires_version', 'new_version', 'files')
        $props = @($m.PSObject.Properties.Name)
        foreach ($p in $props) { if ($allowedTop -cnotcontains $p) { throw ("Manifesto: campo desconhecido '{0}'." -f $p) } }
        foreach ($k in $allowedTop) {
            if (([regex]::Matches($mText, ('"' + $k + '"\s*:'))).Count -gt 1) { throw ("Manifesto: chave duplicada '{0}'." -f $k) }
        }
        if ($props -cnotcontains 'schema_version') { throw 'Manifesto: campo schema_version ausente.' }
        if ((-not (Test-JsonInt $m.schema_version)) -or ($m.schema_version -ne 1)) { throw 'Manifesto: schema_version deve ser o numero 1.' }
        if ($props -cnotcontains 'update_id') { throw 'Manifesto: campo update_id ausente.' }
        if (($m.update_id -isnot [string]) -or ($m.update_id -notmatch '^[A-Za-z0-9._-]{1,64}$')) { throw 'Manifesto: update_id deve ser texto (A-Z a-z 0-9 . _ -, ate 64 caracteres).' }
        $script:UpdateId = [string]$m.update_id
        $kind = 'normal'
        if ($props -ccontains 'kind') {
            if (($m.kind -isnot [string]) -or (@('normal', 'infrastructure') -cnotcontains $m.kind)) { throw 'Manifesto: kind deve ser "normal" ou "infrastructure".' }
            $kind = [string]$m.kind
        }
        if (($props -ccontains 'description') -and (($m.description -isnot [string]) -or ($m.description.Length -gt 500))) { throw 'Manifesto: description deve ser texto de ate 500 caracteres.' }
        foreach ($vk in @('requires_version', 'new_version')) {
            if ($props -ccontains $vk) {
                $vv = $m.$vk
                if (($vv -isnot [string]) -or ($vv -notmatch '^\d+\.\d+\.\d+$')) { throw ('Manifesto: {0} deve ser texto no formato N.N.N.' -f $vk) }
            }
        }
        if ($props -cnotcontains 'files') { throw 'Manifesto: campo files ausente.' }
        if (($m.files -isnot [System.Array]) -or (@($m.files).Count -eq 0) -or (@($m.files).Count -gt $MaxEntries)) { throw 'Manifesto: files deve ser uma lista nao vazia.' }
        if (($kind -eq 'infrastructure') -and (-not $AllowInfrastructure)) { throw 'Esta e uma atualizacao de INFRAESTRUTURA (altera scripts centrais). Revise-a e repita com -AllowInfrastructure.' }
        if (($kind -eq 'infrastructure') -and (-not $ExpectedSha256)) { throw 'Atualizacao de INFRAESTRUTURA exige -ExpectedSha256 <sha256 completo informado pelo Claude no chat> (a confirmacao interativa de 8 caracteres nao basta).' }
        if ($props -ccontains 'requires_version') {
            $curVer = Get-AvalonVersion $ProjectRoot
            if ([string]$m.requires_version -ne $curVer) { throw ('Esta atualizacao exige a versao {0}, mas o projeto esta na versao {1}.' -f $m.requires_version, $curVer) }
        }
        $expected = @{}
        foreach ($mf in @($m.files)) {
            if ($mf -isnot [System.Management.Automation.PSCustomObject]) { throw 'Manifesto: cada item de files deve ser um objeto.' }
            $fp = @($mf.PSObject.Properties.Name)
            if (($fp.Count -ne 2) -or ($fp -cnotcontains 'path') -or ($fp -cnotcontains 'sha256')) { throw 'Manifesto: cada item de files deve ter somente path e sha256.' }
            if (($mf.path -isnot [string]) -or ($mf.sha256 -isnot [string])) { throw 'Manifesto: path e sha256 devem ser texto.' }
            $mp = [string]$mf.path
            if ($mp.Contains('\')) { throw ("Manifesto: caminho com barra invertida '{0}' (use /)." -f $mp) }
            $reason = Test-SafeRelativePath $mp
            if ($reason) { throw ("Manifesto: caminho rejeitado '{0}': {1}" -f $mp, $reason) }
            if ($mf.sha256 -cnotmatch '^[0-9a-f]{64}$') { throw ("Manifesto: sha256 invalido para '{0}' (use 64 hex minusculos)." -f $mp) }
            if ($expected.ContainsKey($mp)) { throw ('Manifesto: caminho duplicado ' + $mp) }
            $expected[$mp] = [string]$mf.sha256
        }
        foreach ($k in $names) { if (-not $expected.ContainsKey($k)) { throw ("Arquivo no ZIP nao listado no manifesto (nao autorizado): '{0}'" -f $k) } }
        foreach ($k in @($expected.Keys)) {
            if (-not $entries.ContainsKey($k)) { throw ("Arquivo listado no manifesto ausente do ZIP: '{0}'" -f $k) }
        }
        # Separacao normal x infraestrutura (arquivos centrais e executaveis so em kind=infrastructure)
        foreach ($k in $names) {
            $cls = Get-UpdatePathClass $k
            if ($kind -ne 'infrastructure') {
                if ($cls -eq 'infra') { throw ("'{0}' e arquivo central da infraestrutura: atualizacoes comuns nao podem altera-lo (use kind=infrastructure)." -f $k) }
                if (Test-ExecutableExtension $k) { throw ("'{0}' e um script/executavel: so permitido em atualizacoes de infraestrutura." -f $k) }
            }
        }
        Write-Ok ('ZIP verificado: {0} arquivos autorizados (id: {1}; tipo: {2}).' -f $names.Count, $script:UpdateId, $kind)

        # ---- 3. Transacoes pendentes e trava ----
        if ($DryRun) {
            $pend = @(Get-IncompleteTransactions $br)
            if ($pend.Count -gt 0) { Write-Warn ('Ha {0} transacao(s) incompleta(s); uma aplicacao real sera recusada ate rodar -Recover.' -f $pend.Count) }
        }
        else {
            $lock = Get-ExclusiveLock (Join-Path $txRoot '.lock')
            $pend = @(Get-IncompleteTransactions $br)
            if ($pend.Count -gt 0) { throw ('Ha {0} transacao(s) de atualizacao incompleta(s) (ultima: {1}, estado {2}). Rode  .\scripts\Apply-Update.ps1 -Recover  antes de aplicar outra atualizacao.' -f $pend.Count, $pend[0].Id, $pend[0].Status) }
        }

        # ---- 4. Area de preparo (transacao real ou temporaria no DryRun) e extracao verificada ----
        $txId = ''
        if ($DryRun) { $newDir = Join-Path $snapDir 'new' }
        else {
            $txId = 'tx_' + (Get-Date).ToString('yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0, 6)
            $txDir = Join-Path $txRoot $txId
            [void][System.IO.Directory]::CreateDirectory($txDir)
            Update-TxState $txDir @{ schema_version = 1; id = $txId; status = 'preparing'; message = ''; update_id = $script:UpdateId; kind = $kind; zip_name = $script:ZipName; zip_sha256 = $script:ZipSha; project_root = $ProjectRoot }
            $newDir = Join-Path $txDir 'new'
        }
        [void][System.IO.Directory]::CreateDirectory($newDir)
        foreach ($rel in @($names | Sort-Object)) {
            $dst = Resolve-FullPath (Join-Path $newDir ($rel.Replace('/', '\')))
            if (-not (Test-PathInside $dst $newDir)) { throw ('Caminho de preparo fora da area temporaria: ' + $rel) }
            $ent = $entries[$rel]
            $h = Export-ZipEntryToFile $ent $dst $ent.Length
            if ($h -ne $expected[$rel]) { throw ('SHA-256 diverge do manifesto em {0} (esperado {1}, obtido {2}).' -f $rel, $expected[$rel], $h) }
        }
        $zip.Dispose()
        $zip = $null
        if ($kind -eq 'infrastructure') {
            foreach ($rel in $names) {
                if ((Test-ExecutableExtension $rel) -and (@('.ps1', '.cmd') -contains [System.IO.Path]::GetExtension($rel).ToLowerInvariant())) {
                    $why = Test-StagedScript (Join-Path $newDir ($rel.Replace('/', '\'))) $rel
                    if ($why) { throw ('Verificacao estatica falhou (nada foi executado): ' + $why) }
                }
                elseif (Test-ExecutableExtension $rel) { throw ("Tipo de arquivo executavel nao suportado em atualizacoes: '{0}'" -f $rel) }
            }
            Write-Ok 'Scripts da atualizacao: somente ASCII e sintaxe valida (verificados sem executar).'
        }
        Write-Ok 'Arquivos preparados na area temporaria e conferidos contra o manifesto.'

        # ---- 5. Plano ----
        $plan = New-Object System.Collections.ArrayList
        foreach ($rel in @($expected.Keys | Sort-Object)) {
            $dest = Resolve-FullPath (Join-Path $ProjectRoot ($rel.Replace('/', '\')))
            Assert-DestSafe $ProjectRoot $dest $rel
            $action = 'NOVO'
            $before = $null
            if ([System.IO.File]::Exists($dest)) {
                $before = Get-FileSha256 $dest
                if ($before -eq $expected[$rel]) { $action = 'IGUAL' } else { $action = 'SUBSTITUI' }
            }
            [void]$plan.Add([pscustomobject]@{ Rel = $rel; Dest = $dest; Action = $action; Before = $before })
        }
        if ($kind -eq 'infrastructure') {
            # Ordem segura: Common.ps1 e, por ultimo, Apply-Update.ps1 (os que todos os outros scripts carregam).
            $late = @('scripts/common.ps1', 'scripts/apply-update.ps1')
            $first = @($plan | Where-Object { $late -notcontains $_.Rel.ToLowerInvariant() })
            $last = @()
            foreach ($lr in $late) { $last += @($plan | Where-Object { $_.Rel.ToLowerInvariant() -eq $lr }) }
            $plan = New-Object System.Collections.ArrayList
            foreach ($x in @($first + $last)) { [void]$plan.Add($x) }
        }
        $nNew = @($plan | Where-Object { $_.Action -eq 'NOVO' }).Count
        $nRep = @($plan | Where-Object { $_.Action -eq 'SUBSTITUI' }).Count
        $nSame = @($plan | Where-Object { $_.Action -eq 'IGUAL' }).Count
        $script:Changed = $nNew + $nRep
        Write-Host ''
        Write-Host ('Plano (tipo: {0}):' -f $kind)
        foreach ($p in $plan) { Write-Host ('  {0,-10} {1}' -f $p.Action, $p.Rel) }
        Write-Host ('Resumo: {0} novo(s), {1} a substituir, {2} ja igual(is).' -f $nNew, $nRep, $nSame)
        Write-Host ''
        if ($kind -eq 'infrastructure') { Write-Warn 'ATUALIZACAO DE INFRAESTRUTURA: altera os scripts que protegem o projeto. Aplique somente se o SHA-256 vier do Claude no chat.' }

        if ($script:Changed -eq 0) {
            Write-Ok 'Nada a fazer: todos os arquivos ja estao iguais.'
            if ($null -ne $txDir) { Update-TxState $txDir @{ status = 'discarded'; message = 'sem mudancas' }; Remove-TxNewDir $txDir }
            $script:Outcome = 'sem-mudancas'
            return 0
        }
        if ($DryRun) {
            Write-Ok 'DryRun: nenhuma transacao criada e nenhuma alteracao feita no projeto.'
            $script:Outcome = 'dryrun'
            return 0
        }

        # ---- 6. Confirmacao do SHA-256 (origem) ----
        if (-not $ExpectedSha256) { Confirm-ZipHash $script:ZipSha '' }

        # ---- 7. Registro da transacao ANTES da primeira modificacao ----
        $planFiles = New-Object System.Collections.ArrayList
        foreach ($p in $plan) {
            $rbRel = ''
            if ($p.Action -eq 'SUBSTITUI') {
                $rbRel = 'rollback/' + $p.Rel
                $rbFull = Join-Path $txDir ('rollback\' + $p.Rel.Replace('/', '\'))
                [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $rbFull))
                [System.IO.File]::Copy($p.Dest, $rbFull, $false)
                if ((Get-FileSha256 $rbFull) -ne $p.Before) { throw ('Falha ao preservar o original (rollback) de ' + $p.Rel) }
            }
            [void]$planFiles.Add([ordered]@{ rel = $p.Rel; action = $p.Action; before = [string]$p.Before; expected = [string]$expected[$p.Rel]; rollback = $rbRel })
        }
        $planObj = [ordered]@{
            schema_version = 1; id = $txId; created = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
            project_root = $ProjectRoot; update_id = $script:UpdateId; kind = $kind
            zip_name = $script:ZipName; zip_sha256 = $script:ZipSha; files = @($planFiles)
        }
        if ($kind -eq 'infrastructure') {
            Write-Info 'Infraestrutura: preservando snapshot completo de scripts\ (scripts_old) antes de aplicar...'
            $snapEntries = @(New-ScriptsSnapshot $txDir $ProjectRoot)
            $why = Test-ScriptsSnapshot $txDir $snapEntries
            if ($why) { throw ('Snapshot de scripts\ incompleto ou divergente (a atualizacao NAO foi iniciada): ' + $why) }
            Write-SnapshotSums $txDir $snapEntries
            $planObj['scripts_snapshot'] = @($snapEntries)
            Write-Ok ('Snapshot de scripts\ verificado: {0} arquivo(s).' -f $snapEntries.Count)
        }
        Write-JsonAtomic (Join-Path $txDir 'plan.json') $planObj
        Write-Info 'Criando backup "pre-update" antes de aplicar...'
        $pre = Invoke-ProjectBackup -ProjectRoot $ProjectRoot -BackupRoot $br -Label 'pre-update'
        Write-Ok ('Backup pre-update: ' + $pre.Path)
        if ($pre.Skipped.Count -gt 0) { Write-Warn 'O backup pre-update NAO inclui links/juncoes ignorados (veja o arquivo .skipped.txt ao lado do ZIP).' }
        Update-TxState $txDir @{ status = 'ready'; message = 'plano, originais e backup registrados'; backup_path = $pre.Path; backup_sha256 = $pre.Sha256 }
        Write-Info ('Transacao registrada: ' + $txDir)
        Invoke-FaultPoint 'apply_after_ready'
        if ($kind -eq 'infrastructure') {
            # Reverificacao a partir do que esta GRAVADO em disco (plan.json), imediatamente antes do primeiro BEGIN.
            Invoke-FaultPoint 'snapshot_recheck' (Join-Path $txDir 'scripts_old\Common.ps1')
            $pj = Read-JsonFile (Join-Path $txDir 'plan.json')
            $why = 'plan.json ilegivel ou sem snapshot'
            if (($null -ne $pj) -and (@($pj.PSObject.Properties.Name) -contains 'scripts_snapshot')) { $why = Test-ScriptsSnapshot $txDir @($pj.scripts_snapshot) }
            if ($why) { throw ('Snapshot de scripts\ incompleto ou divergente na rechecagem (a atualizacao NAO foi iniciada): ' + $why) }
            Update-TxState $txDir @{ scripts_snapshot = 'verified'; scripts_snapshot_files = @($pj.scripts_snapshot).Count }
            Write-Ok 'Snapshot reverificado imediatamente antes de aplicar.'
        }

        # ---- 8. Aplicacao (journal write-ahead: BEGIN antes da copia, DONE depois) ----
        $applyStarted = $true
        Update-TxState $txDir @{ status = 'applying'; message = '' }
        $journal = Join-Path $txDir 'journal.log'
        foreach ($p in $plan) {
            if ($p.Action -eq 'IGUAL') { continue }
            $src = Join-Path $newDir ($p.Rel.Replace('/', '\'))
            Assert-DestSafe $ProjectRoot $p.Dest $p.Rel
            if ($p.Action -eq 'SUBSTITUI') {
                if ((-not [System.IO.File]::Exists($p.Dest)) -or ((Get-FileSha256 $p.Dest) -ne $p.Before)) { throw ('O arquivo mudou depois do plano (abortando): ' + $p.Rel) }
            }
            elseif ([System.IO.File]::Exists($p.Dest)) { throw ('O arquivo passou a existir depois do plano (abortando): ' + $p.Rel) }
            New-DirsJournaled $p.Dest $ProjectRoot $journal
            Add-JournalLine $journal ("BEGIN`t" + $p.Rel)
            Invoke-FaultPoint 'apply_after_begin'
            Copy-FileAtomic $src $p.Dest ([string]$expected[$p.Rel]) $journal $ProjectRoot
            Add-JournalLine $journal ("DONE`t" + $p.Rel)
            Invoke-FaultPoint 'apply_after_file'
        }
        foreach ($p in $plan) {
            if ($p.Action -eq 'IGUAL') { continue }
            if ((Get-FileSha256 $p.Dest) -ne $expected[$p.Rel]) { throw ('Verificacao pos-copia falhou em ' + $p.Rel) }
        }
        Write-Ok ('{0} arquivo(s) aplicado(s).' -f $script:Changed)

        # ---- 9. Validacao; falha -> rollback automatico ----
        Update-TxState $txDir @{ status = 'validating'; message = '' }
        Invoke-FaultPoint 'apply_before_validate'
        Write-Info 'Executando Validate.ps1...'
        $vcode = Invoke-ScriptChild (Join-Path $ProjectRoot 'scripts\Validate.ps1') @('-ProjectRoot', $ProjectRoot, '-BackupRoot', $br, '-IgnoreTransaction', $txId)
        if ($vcode -ne 0) {
            Write-Fail 'Validacao FALHOU apos a atualizacao. Restaurando os arquivos originais...'
            $code = Complete-Rollback $txDir 'validacao falhou apos a atualizacao'
            if ($code -eq 2) { $script:Outcome = 'revertido' } else { $script:Outcome = 'rollback-incompleto' }
            return $code
        }
        Update-TxState $txDir @{ status = 'committed'; message = 'validacao aprovada' }
        Remove-TxNewDir $txDir
        $script:Outcome = 'aplicado'
        Write-Ok 'Validacao aprovada. Atualizacao concluida.'
        Write-Info 'Proximo passo: .\scripts\Checkpoint.ps1 -Message "<descricao da atualizacao>"'
        return 0
    }
    catch {
        $msg = $_.Exception.Message
        Write-Fail $msg
        $code = 1
        if ($null -ne $txDir) {
            try {
                if ($applyStarted) {
                    Write-Fail 'Erro durante a aplicacao: restaurando os arquivos alterados...'
                    $code = Complete-Rollback $txDir $msg
                    if ($code -eq 2) { $script:Outcome = 'revertido' } else { $script:Outcome = 'rollback-incompleto' }
                }
                else {
                    Update-TxState $txDir @{ status = 'discarded'; message = $msg }
                    Remove-TxNewDir $txDir
                    $script:Outcome = 'rejeitado'
                }
            }
            catch {
                Write-Fail ('Falha ao registrar/recuperar a transacao: ' + $_.Exception.Message)
                Write-Fail 'Rode  .\scripts\Apply-Update.ps1 -Recover'
                $code = 3
                $script:Outcome = 'rollback-incompleto'
            }
        }
        return $code
    }
    finally {
        if ($null -ne $zip) { $zip.Dispose() }
        if (($null -ne $snapDir) -and ($null -ne $stagingRoot)) {
            $okClean = $false
            try { $okClean = Remove-OwnedTree $snapDir $stagingRoot 'upd_*' } catch { $okClean = $false }
            if (-not $okClean) { Write-Warn ('Nao foi possivel limpar a area temporaria ({0}); pode apaga-la manualmente.' -f $snapDir) }
        }
        if ($null -ne $lock) { $lock.Dispose() }
    }
}

# ---------------------------------------------------------------------
# Principal
# ---------------------------------------------------------------------
$exitCode = 1
try {
    if ($PSCmdlet.ParameterSetName -eq 'Recover') { $out = @(Invoke-RecoverFlow) } else { $out = @(Invoke-ApplyFlow) }
    $exitCode = [int]$out[$out.Count - 1]
}
catch {
    Write-Fail $_.Exception.Message
    $exitCode = 1
}
if ($null -ne $script:BackupRootResolved) {
    Add-UpdateLog $script:BackupRootResolved $script:UpdateId $script:ZipName $script:ZipSha $script:Outcome $script:Changed
}
exit $exitCode
