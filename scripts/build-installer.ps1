<#
.SYNOPSIS
    用 Inno Setup 把配置打成一个 setup.exe。

.DESCRIPTION
    产物：dist\leafysnap-<版本>-setup.exe
      * 双击即装，装到小狼毫的用户目录（自动读注册表里自定义的目录）
      * 会出现在「应用和功能」里，可正常卸载（只删装进去的配置，保留用户词库）
      * 静默安装：setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
      * 自定义目录：setup.exe /DIR="D:\Rime"

    需要 Inno Setup 6 的 ISCC.exe。没装的话脚本会告诉你装哪个：
        winget install JRSoftware.InnoSetup

.PARAMETER Version
    版本号，默认读 upstream\manifest.json 的 leafysnap_version。

.PARAMETER OutDir
    输出目录，默认 <仓库>\dist。

.PARAMETER IsccPath
    手动指定 ISCC.exe；默认自动查找。

.PARAMETER StageOnly
    只生成暂存目录、不调 ISCC（调试用）。

.EXAMPLE
    .\scripts\build-installer.ps1
    .\scripts\build-installer.ps1 -Version 1.1.0
#>
[CmdletBinding()]
param(
    [string]$Version,
    [string]$OutDir,
    [string]$IsccPath,
    [switch]$StageOnly,
    [switch]$SkipPreflight,
    [switch]$AutoSync
)

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$RimeTree = Join-Path $RepoRoot 'rime'
$ManifestPath = Join-Path $RepoRoot 'upstream\manifest.json'
$IssPath = Join-Path $RepoRoot 'installer\leafysnap.iss'

if (-not (Test-Path -LiteralPath $ManifestPath)) { throw "找不到清单：$ManifestPath" }
if (-not (Test-Path -LiteralPath $IssPath)) { throw "找不到安装器脚本：$IssPath" }
if (-not $Version) {
    $manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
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

# ---------- 1. 暂存目录 ----------
$stage = Join-Path ([IO.Path]::GetTempPath()) ('leafysnap-iss-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $stage | Out-Null

Write-Host ''
Write-Host ("  leafysnap · 生成 setup.exe v{0}" -f $Version) -ForegroundColor White
Write-Host ("  暂存：{0}" -f $stage) -ForegroundColor DarkGray
Write-Host ''

# rime/ 整体复制（这是装进 %APPDATA%\Rime 的负载）
$rimeStage = Join-Path $stage 'rime'
New-Item -ItemType Directory -Force -Path $rimeStage | Out-Null
$count = 0
Get-ChildItem -LiteralPath $RimeTree -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($RimeTree.Length + 1)
    $dst = Join-Path $rimeStage $rel
    $parent = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
    $count++
}
# 清单 + 辅助脚本（只在安装时解压到临时目录用）
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'upstream') | Out-Null
Copy-Item -LiteralPath $ManifestPath -Destination (Join-Path $stage 'upstream\manifest.json') -Force
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'installer') | Out-Null
Copy-Item -LiteralPath (Join-Path $RepoRoot 'scripts\fetch-grammar.ps1') -Destination (Join-Path $stage 'installer\fetch-grammar.ps1') -Force
Copy-Item -LiteralPath (Join-Path $RepoRoot 'upstream\external.json') -Destination (Join-Path $stage 'installer\external.json') -Force
Set-Content -LiteralPath (Join-Path $stage 'installer\want-grammar.txt') -Value '0' -Encoding ASCII -NoNewline
foreach ($s in 'pre-install.ps1', 'post-install.ps1', 'deploy.cmd', 'merge-local-dicts.ps1') {
    $src = if ($s -eq 'merge-local-dicts.ps1') { Join-Path $RepoRoot 'scripts\merge-local-dicts.ps1' } else { Join-Path $RepoRoot ('installer\' + $s) }
    if (-not (Test-Path -LiteralPath $src)) { throw "缺少安装器脚本：$src" }
    Copy-Item -LiteralPath $src -Destination (Join-Path (Join-Path $stage 'installer') $s) -Force
}
    # 打包策略：个人词库 / 审核字典 / 大模型不进包
    $pkgFilter = Join-Path $RepoRoot 'scripts\apply-packaging-filter.ps1'
    if (Test-Path -LiteralPath $pkgFilter) {
        Push-Location $RepoRoot
        try { & $pkgFilter -StageDir $stage } finally { Pop-Location }
    }
Write-Host ("  暂存完成：{0} 个配置文件" -f $count)

if ($StageOnly) {
    Write-Host ("  暂存目录：{0}（未编译）" -f $stage) -ForegroundColor Yellow
    exit 0
}

# ---------- 2. 找 ISCC ----------
if (-not $IsccPath) {
    $cands = @(
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
        "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
    )
    foreach ($c in $cands) { if (Test-Path -LiteralPath $c) { $IsccPath = $c; break } }
    if (-not $IsccPath) {
        $cmd = Get-Command iscc -ErrorAction SilentlyContinue
        if ($cmd) { $IsccPath = $cmd.Source }
    }
}
if (-not $IsccPath) {
    Write-Host '  找不到 Inno Setup 6 的 ISCC.exe。' -ForegroundColor Red
    Write-Host '  装一个再跑（约 5 MB）：' -ForegroundColor Yellow
    Write-Host '    winget install JRSoftware.InnoSetup' -ForegroundColor Yellow
    Write-Host '  或者从 https://jrsoftware.org/isdl.php 下载安装。' -ForegroundColor Yellow
    Write-Host ''
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    exit 2
}

# ---------- 3. 编译 ----------
Write-Host ("  编译中（{0}）…" -f (Split-Path -Leaf $IsccPath)) -ForegroundColor DarkGray
$sw = [Diagnostics.Stopwatch]::StartNew()
$args = @(
    '/Qp'
    "/DStage=$stage"
    "/DVersion=$Version"
    "/DAppName=leafysnap"
    "/DOutDir=$OutDir"
    $IssPath
)
$out = & $IsccPath @args 2>&1
$code = $LASTEXITCODE
$sw.Stop()

if ($code -ne 0) {
    Write-Host '  编译失败：' -ForegroundColor Red
    $out | Select-Object -Last 25 | ForEach-Object { Write-Host ("    " + $_) -ForegroundColor Red }
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    exit 1
}

Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue

$exe = Join-Path $OutDir ("leafysnap-{0}-setup.exe" -f $Version)
if (-not (Test-Path -LiteralPath $exe)) {
    Write-Host '  编译返回成功但没找到产物，检查 OutputDir 设置。' -ForegroundColor Red
    $out | Select-Object -Last 15 | ForEach-Object { Write-Host ("    " + $_) }
    exit 1
}

$size = (Get-Item -LiteralPath $exe).Length
$hash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLower()

Write-Host ''
Write-Host ("  ✓ {0}" -f $exe) -ForegroundColor Green
Write-Host ("    {0:N1} MB · 编译 {1:N0} 秒 · sha256 {2}" -f ($size / 1MB), $sw.Elapsed.TotalSeconds, $hash)
Write-Host ''

# ---------- 4. 追加到校验和文件 ----------
$sumFile = Join-Path $OutDir 'SHA256SUMS.txt'
if (Test-Path -LiteralPath $sumFile) {
    $content = Get-Content -LiteralPath $sumFile -Raw -Encoding UTF8
    $line = "{0}  {1}" -f $hash, (Split-Path -Leaf $exe)
    if ($content -notmatch [regex]::Escape((Split-Path -Leaf $exe))) {
        [IO.File]::WriteAllText($sumFile, $content.TrimEnd() + "`r`n" + $line + "`r`n", (New-Object Text.UTF8Encoding($false)))
        Write-Host ("    已追加到 {0}" -f $sumFile) -ForegroundColor DarkGray
    }
}
Write-Host ''
Write-Host '  用法：' -ForegroundColor White
Write-Host '    双击安装（默认装到小狼毫用户目录，自动部署）'
Write-Host ("    静默：leafysnap-{0}-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -f $Version)
Write-Host '    指定目录：/DIR="D:\Rime"（与注册表里的用户目录不一致时不会自动部署）'
Write-Host ''
exit 0
