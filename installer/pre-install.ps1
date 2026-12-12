<#
.SYNOPSIS
    安装前的备份步骤（由 setup.exe 在复制文件之前调用）。

.DESCRIPTION
    按 upstream\manifest.json 逐个比对目标目录里已有的文件，
    把「内容不同、即将被覆盖」的那些复制到
        <目标目录>\_leafysnap-backup-yyyyMMdd-HHmmss\
    这样用户随时能退回去。个人数据（*.userdb / sync / user.yaml）一律不碰。

    退出码：0 = 成功（包括没有需要备份的文件）；1 = 出错。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$TargetDir,
    [Parameter(Mandatory = $true)][string]$Manifest,
    [string]$SourceDir,
    [string]$Log
)

$ErrorActionPreference = 'Stop'

$script:LogPath = $Log
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

function Say([string]$text) {
    if (-not $script:LogPath) { return }
    try { Add-Content -LiteralPath $script:LogPath -Value $text -Encoding UTF8 } catch { }
}

try {
    if (-not (Test-Path -LiteralPath $Manifest)) {
        Say "WARN: 找不到清单 $Manifest，跳过备份"
        Say "BACKUP=0"
        exit 0
    }
    if (-not (Test-Path -LiteralPath $TargetDir)) { New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null }

    # 记录本机现有挂载与 registry，装完由 post-install.ps1 把包里没有的词库补回去
    $merge = Join-Path (Split-Path -Parent $PSCommandPath) 'merge-local-dicts.ps1'
    if (Test-Path -LiteralPath $merge) {
        $snapFile = Join-Path $env:LOCALAPPDATA 'leafysnap\local-dicts.json'
        try { & $merge -Action snapshot -TargetDir $TargetDir -SnapshotFile $snapFile | Out-Null }
        catch { Say ("WARN: 记录本机词库失败：" + $_.Exception.Message) }
    }

    $mf = Get-Content -LiteralPath $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json
    Say ("INFO: 清单 v{0}，{1} 个文件" -f $mf.leafysnap_version, $mf.files.Count)

    $needBackup = New-Object System.Collections.ArrayList
    foreach ($f in $mf.files) {
        $rel = ([string]$f.path) -replace '/', '\'
        $dest = Join-Path $TargetDir $rel
        if (-not (Test-Path -LiteralPath $dest)) { continue }
        if ($SourceDir) {
            $src = Join-Path $SourceDir $rel
            if (-not (Test-Path -LiteralPath $src)) { continue }
            if ((Get-Item -LiteralPath $dest).Length -eq (Get-Item -LiteralPath $src).Length) {
                $h1 = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
                $h2 = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
                if ($h1 -eq $h2) { continue }
            }
        }
        $null = $needBackup.Add($rel)
    }

    if ($needBackup.Count -eq 0) {
        Say "INFO: 没有需要备份的旧文件"
        Say "BACKUP=0"
        exit 0
    }

    $backupDir = Join-Path $TargetDir ('_leafysnap-backup-' + $stamp)
    foreach ($rel in $needBackup) {
        $src = Join-Path $TargetDir $rel
        $dst = Join-Path $backupDir $rel
        $parent = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Force
    }
    Say ("INFO: 已备份 {0} 个文件到 {1}" -f $needBackup.Count, $backupDir)
    Say ("BACKUP={0}" -f $backupDir)
    exit 0
}
catch {
    Say ("ERROR: 备份失败：" + $_.Exception.Message)
    Say "BACKUP=0"
    exit 1
}
