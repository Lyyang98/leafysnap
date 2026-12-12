<#
.SYNOPSIS
    把本机 %APPDATA%\Rime 里的改动反向导出回仓库。

.DESCRIPTION
    平时你是在小狼毫的用户目录里改配置的（改 *.custom.yaml、加词库、调 lua …），
    这个脚本把「本机正在用的」配置和你仓库里的那份做对比，
    把有改动 / 新增的文件同步回仓库的 rime/ 目录，然后刷新清单。

    安全约定：
      * 默认只同步清单里登记过的文件 + 符合 -IncludeNew 模式的已知类型
      * 永远不会同步个人数据：user.yaml / installation.yaml / *.userdb /
        sync/ / build/ / 备份目录 / 日志
      * 同步前会列出差异，-DryRun 可以先看再决定

.PARAMETER Target
    本机的 Rime 用户目录，默认 %APPDATA%\Rime。

.PARAMETER IncludeNew
    连目标目录里新出现、仓库还没有的配置类文件一起收录。

.PARAMETER NoManifest
    不刷新 upstream/manifest.json。

.PARAMETER DryRun
    只列差异，不复制。

.EXAMPLE
    .\scripts\export.ps1
    .\scripts\export.ps1 -DryRun
    .\scripts\export.ps1 -IncludeNew
#>
[CmdletBinding()]
param(
    [string]$Target,
    [switch]$IncludeNew,   # 已废弃：现在默认就收录新文件
    [switch]$NoNew,       # 只同步清单里登记过的文件，不收录新建的
    [switch]$NoManifest,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$RimeTree = Join-Path $RepoRoot 'rime'
$ManifestPath = Join-Path $RepoRoot 'upstream\manifest.json'

function Write-Ok([string]$t) { Write-Host ("  ✓ " + $t) -ForegroundColor Green }
function Write-Warn2([string]$t) { Write-Host ("  ! " + $t) -ForegroundColor Yellow }
function Write-Step([string]$t) { Write-Host ("  · " + $t) }

if (-not $Target) { $Target = Join-Path $env:APPDATA 'Rime' }
if (-not (Test-Path -LiteralPath $Target)) { throw "找不到本机 Rime 目录：$Target" }
if (-not (Test-Path -LiteralPath $ManifestPath)) { throw "找不到清单：$ManifestPath" }

$manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

# 个人数据 / 运行时产物：绝不导出
$ExcludeNames = @('user.yaml', 'installation.yaml', 'rime.weasel.log', 'rime.weasel.prn',
                  'rime.weasel.json', 'Thumbs.db', '.DS_Store')
$ExcludeDirPatterns = @('build', 'sync', '*.userdb', '_leafysnap-backup-*', '__pycache__', '.git')

# -IncludeNew 时允许收录的「配置类」文件
$IncludePatterns = @(
    '*.custom.yaml', '*.schema.yaml', '*.dict.yaml', '*.yaml', '*.txt', '*.json',
    'lua/*.lua', 'lua/*.db',
    'domain_dicts/*.dict.yaml', 'domain_dicts/**/*.txt', 'domain_dicts/**/*.md', 'domain_dicts/registry.json',
    'opencc/*.json', 'opencc/*.txt',
    'data/**/*.txt', 'data/**/*.json',
    'tools/*.py', 'tools/*.ps1', 'tools/*.mjs', 'docs/*.md', '*.md', 'moderation/*.json', 'moderation/*.md', 'moderation/**/*.json'
)

function Test-Excluded([string]$rel) {
    $parts = $rel -split '[\\/]'
    foreach ($p in $parts) {
        foreach ($pat in $ExcludeDirPatterns) {
            if ($p -like $pat) { return $true }
        }
    }
    foreach ($n in $ExcludeNames) {
        if ([string]::Equals((Split-Path -Leaf $rel), $n, 'OrdinalIgnoreCase')) { return $true }
    }
    if ($rel -like '*.log' -or $rel -like '*.userdb*' -or $rel -like '*.bin') { return $true }
    # 旧的手工备份目录、第三方许可文件：不属于配置，不导出
    if ($rel -like '_backup-*' -or $rel -like '*\_backup-*\*') { return $true }
    if ((Split-Path -Leaf $rel) -like 'LICENSE-*') { return $true }
    return $false
}

function Test-Included([string]$rel) {
    $relSlash = $rel -replace '\\', '/'
    foreach ($pat in $IncludePatterns) {
        if ($relSlash -like $pat) { return $true }
    }
    return $false
}

Write-Host ''
Write-Host '  leafysnap · 从本机配置导出回仓库' -ForegroundColor White
Write-Host ("  来源：$Target") -ForegroundColor DarkGray
Write-Host ("  目标：$RimeTree") -ForegroundColor DarkGray
Write-Host ''

# ---------- 1. 清单里登记过的文件 ----------
$checked = 0
$updated = @()
$deleted = @()
foreach ($f in $manifest.files) {
    $rel = [string]$f.path
    $relNative = $rel -replace '/', '\'
    $src = Join-Path $Target $relNative
    $dst = Join-Path $RimeTree $relNative
    $checked++
    if (-not (Test-Path -LiteralPath $src)) {
        if (Test-Path -LiteralPath $dst) { $deleted += $rel }
        continue
    }
    $h1 = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
    $h2 = $null
    if (Test-Path -LiteralPath $dst) { $h2 = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash }
    if ($h1 -ne $h2) {
        $updated += [pscustomobject]@{ Rel = $rel; Size = (Get-Item -LiteralPath $src).Length; New = (-not $h2) }
        if (-not $DryRun) {
            $parent = Split-Path -Parent $dst
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            Copy-Item -LiteralPath $src -Destination $dst -Force
        }
    }
}

Write-Host ("  清单内文件 {0} 个，有差异 {1} 个：" -f $checked, $updated.Count)
foreach ($u in $updated) {
    $tag = if ($u.New) { '新增' } else { '更新' }
    Write-Host ("    [{0}] {1}  ({2:N0} KB)" -f $tag, $u.Rel, ($u.Size / 1KB)) -ForegroundColor Yellow
}
if ($deleted.Count -gt 0) {
    Write-Warn2 ("目标目录里少了 {0} 个清单文件（不会自动删除仓库里的）：" -f $deleted.Count)
    foreach ($d in $deleted) { Write-Host ("    - " + $d) -ForegroundColor DarkYellow }
}

# ---------- 2. 新出现的配置文件 ----------
if (-not $NoNew) {
    $newOnes = @()
    $allFiles = Get-ChildItem -LiteralPath $Target -Recurse -File -Force -ErrorAction SilentlyContinue
    $known = @{}
    foreach ($f in $manifest.files) { $known[([string]$f.path)] = $true }
    foreach ($file in $allFiles) {
        $rel = $file.FullName.Substring($Target.Length + 1)
        $relSlash = $rel -replace '\\', '/'
        if (Test-Excluded $relSlash) { continue }
        if ($known.ContainsKey($relSlash)) { continue }
        if (-not (Test-Included $relSlash)) { continue }
        $newOnes += [pscustomobject]@{ Rel = $relSlash; Size = $file.Length }
    }
    Write-Host ("  仓库里没有的配置文件 {0} 个：" -f $newOnes.Count)
    foreach ($n in $newOnes) {
        Write-Host ("    [新增] {0}  ({1:N0} KB)" -f $n.Rel, ($n.Size / 1KB)) -ForegroundColor Yellow
        if (-not $DryRun) {
            $dst = Join-Path $RimeTree ($n.Rel -replace '/', '\')
            $parent = Split-Path -Parent $dst
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            Copy-Item -LiteralPath (Join-Path $Target ($n.Rel -replace '/', '\')) -Destination $dst -Force
        }
    }
}

# ---------- 3. 刷新清单 ----------
if ($DryRun) {
    Write-Host ''
    Write-Warn2 'DryRun：没有写任何文件'
} elseif ($updated.Count -gt 0 -and (-not $NoManifest)) {
    Write-Host ''
    Write-Step '刷新 upstream\manifest.json'
    $ver = '1.0.0'
    if ($manifest.PSObject.Properties.Name -contains 'leafysnap_version') { $ver = [string]$manifest.leafysnap_version }
    & (Join-Path $PSScriptRoot 'update-manifest.ps1') -LeafysnapVersion $ver | ForEach-Object { Write-Host ("    " + $_) }
} else {
    Write-Host ''
    Write-Ok '仓库已是本机最新状态'
}

Write-Host ''
if ($DryRun) { exit 0 }
if ($updated.Count -gt 0) {
    Write-Host '  记得提交：' -ForegroundColor White
    Write-Host '    git add -A; git commit -m "sync: 更新本机配置"; git push'
}
Write-Host ''
exit 0
