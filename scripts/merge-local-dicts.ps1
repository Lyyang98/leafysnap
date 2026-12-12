<#
.SYNOPSIS
    安装时保护「安装包之外的本机自定义词库」。

.DESCRIPTION
    安装器会用包里的 rime_ice.dict.yaml 覆盖本机的同名文件。如果本机还挂着
    一些包里没有的词库（自己 import 的），覆盖后那些挂载就没了 —— 词库文件还在，
    但不生效，registry 里也查不到，看起来就是"词库丢了"。

    这个脚本分两步避免这件事：

      snapshot  复制文件之前，记录本机当前的挂载项与 registry 条目
      apply     复制之后，把「本机有、包里没有」的挂载项和 registry 条目补回去

    补回时挂载行追加在 import_tables 末尾（权重最低），并加注释标明来源；
    想调整顺序直接手改那一行即可。

.PARAMETER Action
    snapshot / apply。

.PARAMETER TargetDir
    本机 Rime 用户目录。

.PARAMETER SnapshotFile
    快照文件路径。snapshot 时写入，apply 时读取。

.EXAMPLE
    .\merge-local-dicts.ps1 -Action snapshot -TargetDir "$env:APPDATA\Rime" -SnapshotFile "$env:TEMP\ld.json"
    .\merge-local-dicts.ps1 -Action apply    -TargetDir "$env:APPDATA\Rime" -SnapshotFile "$env:TEMP\ld.json"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('snapshot', 'apply')][string]$Action,
    [Parameter(Mandatory = $true)][string]$TargetDir,
    [Parameter(Mandatory = $true)][string]$SnapshotFile
)

$ErrorActionPreference = 'Stop'

function Get-ActiveMounts([string]$file) {
    $result = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $file)) { return $result }
    foreach ($line in [IO.File]::ReadAllLines($file)) {
        if ($line -match '^\s*-\s*(?<m>domain_dicts/[A-Za-z0-9_\-]+)') { $null = $result.Add($Matches['m']) }
    }
    return $result
}

$mainDict = Join-Path $TargetDir 'rime_ice.dict.yaml'
$regPath = Join-Path $TargetDir 'domain_dicts\registry.json'

if ($Action -eq 'snapshot') {
    $mounts = Get-ActiveMounts $mainDict
    $registry = $null
    if (Test-Path -LiteralPath $regPath) {
        try { $registry = Get-Content -LiteralPath $regPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $registry = $null }
    }
    $data = [ordered]@{
        created_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
        target     = $TargetDir
        mounts     = @($mounts)
        registry   = $registry
    }
    $json = $data | ConvertTo-Json -Depth 8
    $parent = Split-Path -Parent $SnapshotFile
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    [IO.File]::WriteAllText($SnapshotFile, $json, (New-Object Text.UTF8Encoding($false)))
    Write-Host ("  已记录本机挂载 {0} 个" -f $mounts.Count)
    exit 0
}

# ------------------------------------------------------------------ apply
if (-not (Test-Path -LiteralPath $SnapshotFile)) {
    Write-Host '  没有快照，跳过本机词库合并'
    exit 0
}
if (-not (Test-Path -LiteralPath $mainDict)) {
    Write-Host '  目标目录里没有 rime_ice.dict.yaml，跳过'
    exit 0
}

$snap = Get-Content -LiteralPath $SnapshotFile -Raw -Encoding UTF8 | ConvertFrom-Json
$oldMounts = @($snap.mounts)
$currentMounts = Get-ActiveMounts $mainDict

$extras = @()
foreach ($m in $oldMounts) {
    if ($currentMounts -contains $m) { continue }
    $file = Join-Path $TargetDir (($m -replace '/', '\') + '.dict.yaml')
    if (Test-Path -LiteralPath $file) { $extras += $m }
}

if ($extras.Count -eq 0) {
    Write-Host '  本机没有额外的词库需要保留'
    exit 0
}

# ---- 1. 把挂载行补回 import_tables 末尾 ----
$lines = [IO.File]::ReadAllLines($mainDict)
$importIdx = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^import_tables:\s*$') { $importIdx = $i; break }
}
if ($importIdx -lt 0) {
    Write-Host '  ! 找不到 import_tables，无法自动补挂载（词库文件仍在，可手动挂载）'
    exit 2
}
$insertAt = $importIdx + 1
for ($i = $importIdx + 1; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^\s+-\s') { $insertAt = $i + 1; continue }
    if ($lines[$i] -match '^\s*$') { continue }
    if ($lines[$i] -match '^\s*#') {
        # 注释紧跟在列表里也算列表区域，但插入点仍取最后一个有效列表项之后
        continue
    }
    break
}

$newLines = New-Object System.Collections.ArrayList
for ($i = 0; $i -lt $lines.Count; $i++) {
    $newLines.Add($lines[$i]) | Out-Null
    if ($i -eq $insertAt - 1) {
        foreach ($m in $extras) {
            $newLines.Add(("  - {0}{1}# 本机原有词库（安装包里没有，安装时自动保留）" -f $m, (' ' * [Math]::Max(2, 34 - $m.Length)))) | Out-Null
        }
    }
}
[IO.File]::WriteAllLines($mainDict, $newLines, (New-Object Text.UTF8Encoding($false)))

# ---- 2. 把 registry 条目补回 ----
if (Test-Path -LiteralPath $regPath) {
    $curReg = Get-Content -LiteralPath $regPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $have = @{}
    foreach ($d in $curReg.domains) { $have[[string]$d.name] = $true }
    $added = 0
    if ($snap.registry -and $snap.registry.domains) {
        foreach ($d in $snap.registry.domains) {
            $mount = [string]$d.mount
            if ($mount -and ($extras -contains $mount) -and -not $have.ContainsKey([string]$d.name)) {
                $curReg.domains = @($curReg.domains) + $d
                $have[[string]$d.name] = $true
                $added++
            }
        }
    }
    if ($added -gt 0) {
        [IO.File]::WriteAllText($regPath, (($curReg | ConvertTo-Json -Depth 8) + "`n"), (New-Object Text.UTF8Encoding($false)))
    }
}

Write-Host ("  已保留 {0} 个本机自有词库：{1}" -f $extras.Count, ($extras -join '、'))
exit 0
