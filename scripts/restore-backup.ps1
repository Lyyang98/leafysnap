<#
.SYNOPSIS
    从 install.ps1 自动生成的备份里恢复配置。

.DESCRIPTION
    install.ps1 每次覆盖旧配置前，会把被覆盖的文件复制到
        <Rime 用户目录>\_leafysnap-backup-yyyyMMdd-HHmmss\
    这个脚本列出这些备份，并把其中一个恢复回去。

    恢复不会动你的用户词库（*.userdb / sync / user.yaml）。

.PARAMETER Target
    Rime 用户目录，默认 %APPDATA%\Rime。

.PARAMETER Backup
    指定备份目录（名字或完整路径）。不给就用最新的一个。

.PARAMETER List
    只列出有哪些备份。

.EXAMPLE
    .\scripts\restore-backup.ps1 -List
    .\scripts\restore-backup.ps1
    .\scripts\restore-backup.ps1 -Backup _leafysnap-backup-20261211-103000
#>
[CmdletBinding()]
param(
    [string]$Target,
    [string]$Backup,
    [switch]$List
)

$ErrorActionPreference = 'Stop'

if (-not $Target) { $Target = Join-Path $env:APPDATA 'Rime' }
if (-not (Test-Path -LiteralPath $Target)) { throw "找不到 Rime 目录：$Target" }

$backups = Get-ChildItem -LiteralPath $Target -Directory -Filter '_leafysnap-backup-*' -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending

if ($List -or -not $Backup) {
    Write-Host ''
    Write-Host '  可用的配置备份：' -ForegroundColor White
    if (-not $backups -or $backups.Count -eq 0) {
        Write-Host '    （没有找到 _leafysnap-backup-* 目录）' -ForegroundColor Yellow
        Write-Host ''
        exit 0
    }
    $i = 0
    foreach ($b in $backups) {
        $i++
        $n = (Get-ChildItem -LiteralPath $b.FullName -Recurse -File -ErrorAction SilentlyContinue).Count
        Write-Host ("    {0}. {1}   ({2} 个文件)" -f $i, $b.Name, $n)
    }
    Write-Host ''
    if ($List) { exit 0 }
    $Backup = $backups[0].Name
    Write-Host ("  未指定 -Backup，默认使用最新的一份：{0}" -f $Backup) -ForegroundColor DarkGray
}

$backupPath = $Backup
if (-not (Test-Path -LiteralPath $backupPath)) {
    $backupPath = Join-Path $Target $Backup
}
if (-not (Test-Path -LiteralPath $backupPath)) { throw "找不到备份目录：$Backup" }

Write-Host ''
Write-Host ("  从 {0} 恢复配置到 {1}" -f $backupPath, $Target) -ForegroundColor White
$files = Get-ChildItem -LiteralPath $backupPath -Recurse -File
$count = 0
foreach ($f in $files) {
    $rel = $f.FullName.Substring($backupPath.Length + 1)
    $dst = Join-Path $Target $rel
    $parent = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
    $count++
}
Write-Host ("  已恢复 {0} 个文件" -f $count) -ForegroundColor Green
Write-Host ''
Write-Host '  下一步：在小狼毫托盘菜单点「重新部署」让它生效。' -ForegroundColor White
Write-Host ''
exit 0
