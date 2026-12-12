<#
.SYNOPSIS
    打包「一键安装包」：full（完整离线）与 slim（精简联网）两个 zip。

.DESCRIPTION
    full  ：仓库里所有文件都打进去（约 45~50 MB），断网也能装。
    slim  ：只打你自己的定制 + 小词库（约 1~2 MB），安装时自动去上游下载
            基础词库（雾凇拼音）；网络不通就装不上。

    两个包里都有 install.cmd / install.ps1，解压后双击 install.cmd 即可。

.PARAMETER Version
    版本号，默认读 upstream\manifest.json 里的 leafysnap_version。

.PARAMETER OutDir
    输出目录，默认 <仓库>\dist。

.PARAMETER Only
    full / slim / both（默认 both）。

.EXAMPLE
    .\scripts\build-release.ps1
    .\scripts\build-release.ps1 -Version 1.1.0 -Only full
#>
[CmdletBinding()]
param(
    [string]$Version,
    [string]$OutDir,
    [ValidateSet('full', 'slim', 'both')]
    [string]$Only = 'both',
    [switch]$SkipPreflight,
    [switch]$AutoSync
)

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$RimeTree = Join-Path $RepoRoot 'rime'
$ManifestPath = Join-Path $RepoRoot 'upstream\manifest.json'

if (-not (Test-Path -LiteralPath $ManifestPath)) { throw "找不到清单：$ManifestPath" }
$manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $Version) {
    $Version = '1.0.0'
    if ($manifest.PSObject.Properties.Name -contains 'leafysnap_version') { $Version = [string]$manifest.leafysnap_version }
}
if (-not $OutDir) { $OutDir = Join-Path $RepoRoot 'dist' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# ---------- 0. 打包前检查：本机自定义词库 / 挂载 / registry 是否都进了仓库 ----------
if (-not $SkipPreflight) {
    $pf = Join-Path $PSScriptRoot 'preflight.ps1'
    if (Test-Path -LiteralPath $pf) {
        & $pf -RepoRoot $RepoRoot
        if ($LASTEXITCODE -ne 0) {
            if ($AutoSync) {
                Write-Host ''
                Write-Host '  本机与仓库不一致，先自动导出一次…' -ForegroundColor Yellow
                & (Join-Path $PSScriptRoot 'export.ps1')
                & $pf -RepoRoot $RepoRoot
                if ($LASTEXITCODE -ne 0) { throw '自动导出后检查仍未通过，已停止打包。' }
            } else {
                throw '打包前检查未通过（见上）。先运行 .\scripts\export.ps1，或加 -AutoSync 让脚本自动同步。'
            }
        }
    }
}

# 包里要带的项目文件（不含 rime/ 内容）
$ProjectFiles = @(
    'install.ps1'
    'install.cmd'
    'README.md'
    '.gitattributes'
)
$ProjectDirs = @('scripts', 'docs', 'licenses', 'upstream')

function New-Staging([string]$name) {
    $stage = Join-Path ([IO.Path]::GetTempPath()) ("leafysnap-pack-" + $name + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    foreach ($f in $ProjectFiles) {
        $src = Join-Path $RepoRoot $f
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $stage -Force }
    }
    foreach ($d in $ProjectDirs) {
        $src = Join-Path $RepoRoot $d
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $dst = Join-Path $stage $d
        New-Item -ItemType Directory -Force -Path $dst | Out-Null
        Get-ChildItem -LiteralPath $src -Recurse -File | ForEach-Object {
            $rel = $_.FullName.Substring($src.Length + 1)
            $target = Join-Path $dst $rel
            $parent = Split-Path -Parent $target
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            Copy-Item -LiteralPath $_.FullName -Destination $target -Force
        }
    }
    return $stage
}

function Get-FileListForMode([string]$mode) {
    $list = @()
    if ($mode -eq 'full') {
        $list = Get-ChildItem -LiteralPath $RimeTree -Recurse -File
    } else {
        foreach ($f in $manifest.files) {
            if ([string]$f.source -ne 'local') { continue }
            $p = Join-Path $RimeTree (([string]$f.path) -replace '/', '\')
            if (Test-Path -LiteralPath $p) { $list += Get-Item -LiteralPath $p }
        }
    }
    return $list
}

function New-Package([string]$mode) {
    $stage = New-Staging $mode
    $rimeStage = Join-Path $stage 'rime'
    New-Item -ItemType Directory -Force -Path $rimeStage | Out-Null
    $files = Get-FileListForMode $mode
    $bytes = [int64]0
    foreach ($f in $files) {
        $rel = $f.FullName.Substring($RimeTree.Length + 1)
        $dst = Join-Path $rimeStage $rel
        $parent = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
        $bytes += $f.Length
    }

    # 打包策略：个人词库 / 审核字典 / 大模型不进包
    $pkgFilter = Join-Path $RepoRoot 'scripts\apply-packaging-filter.ps1'
    if (Test-Path -LiteralPath $pkgFilter) {
        Push-Location $RepoRoot
        try { & $pkgFilter -StageDir $stage } finally { Pop-Location }
    }
    $zipName = "leafysnap-$Version-$mode.zip"
    $zipPath = Join-Path $OutDir $zipName
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    Write-Host ("  打包 {0}（{1} 个文件，{2:N1} MB 原始大小）…" -f $zipName, $files.Count, ($bytes / 1MB))
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zipPath -CompressionLevel Optimal
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue

    $zipSize = (Get-Item -LiteralPath $zipPath).Length
    $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLower()
    Write-Host ("    → {0}  {1:N1} MB" -f $zipPath, ($zipSize / 1MB)) -ForegroundColor Green
    return [pscustomobject]@{
        File   = $zipName
        Path   = $zipPath
        Mode   = $mode
        Size   = $zipSize
        Files  = $files.Count
        Sha256 = $hash
    }
}

Write-Host ''
Write-Host ("  leafysnap · 生成安装包 v{0}" -f $Version) -ForegroundColor White
Write-Host ''

$results = @()
if ($Only -eq 'both' -or $Only -eq 'full') { $results += New-Package 'full' }
if ($Only -eq 'both' -or $Only -eq 'slim') { $results += New-Package 'slim' }

# 校验和文件
$sumFile = Join-Path $OutDir 'SHA256SUMS.txt'
$lines = @()
foreach ($r in $results) { $lines += ("{0}  {1}" -f $r.Sha256, $r.File) }
$now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
$header = @("# leafysnap v$Version  生成于 $now", '# 校验：certutil -hashfile <文件> SHA256  或  sha256sum -c SHA256SUMS.txt', '')
[IO.File]::WriteAllText($sumFile, (($header + $lines) -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding($false)))

Write-Host ''
Write-Host '  汇总：' -ForegroundColor White
foreach ($r in $results) {
    Write-Host ("    {0,-30} {1,8:N1} MB  {2} 个文件" -f $r.File, ($r.Size / 1MB), $r.Files)
}
Write-Host ("    校验和：{0}" -f $sumFile) -ForegroundColor DarkGray
Write-Host ''
Write-Host '  用法：把 zip 发给别人（或拷到新机器）→ 解压 → 双击 install.cmd' -ForegroundColor White
Write-Host '        full 包断网可用；slim 包安装时需要能访问 raw.githubusercontent.com' -ForegroundColor DarkGray
Write-Host ''
exit 0
