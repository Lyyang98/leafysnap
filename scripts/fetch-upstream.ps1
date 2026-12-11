<#
.SYNOPSIS
    下载上游基础文件（雾凇拼音 rime-ice）到指定目录。

.DESCRIPTION
    leafysnap 的「精简模式」用这个脚本补齐基础词库 / 方案 / lua。
    只下载清单里标记为上游的文件，绝不会覆盖你自己定制过的文件。

    支持多镜像逐个重试：
        1) raw.githubusercontent.com
        2) cdn.jsdelivr.net
        3) 清单里自定义的其它镜像

    下载的文件会逐个校验大小；清单里记录了 sha256 的还会校验哈希
    （哈希不一致只警告，说明上游有更新，不会中断）。

.PARAMETER Dest
    目标目录。默认是仓库里的 rime/ 目录（也就是配置树的根）。

.PARAMETER OnlyMissing
    只补缺失的文件（默认行为）。

.PARAMETER Update
    连已存在的上游文件一起刷新（不会动 files[].source = local 的文件）。

.PARAMETER Manifest
    清单路径，默认 <仓库>/upstream/manifest.json。

.PARAMETER Cache
    下载缓存目录，默认 %LOCALAPPDATA%\leafysnap\cache。

.PARAMETER Offline
    只用缓存，不联网。

.EXAMPLE
    .\scripts\fetch-upstream.ps1 -Dest .\rime
    .\scripts\fetch-upstream.ps1 -Dest "$env:TEMP\leafysnap-cache" -Update
#>
[CmdletBinding()]
param(
    [string]$Dest,
    [switch]$OnlyMissing,
    [switch]$Update,
    [string]$Manifest,
    [string]$Cache,
    [switch]$Offline
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $Dest) { $Dest = Join-Path $RepoRoot 'rime' }
if (-not $Manifest) { $Manifest = Join-Path $RepoRoot 'upstream\manifest.json' }
if (-not $Cache) { $Cache = Join-Path $env:LOCALAPPDATA 'leafysnap\cache' }

function Write-Info([string]$msg) { Write-Host "  $msg" }
function Write-Ok([string]$msg) { Write-Host "  $msg" -ForegroundColor Green }
function Write-Warn2([string]$msg) { Write-Host "  $msg" -ForegroundColor Yellow }
function Write-Err2([string]$msg) { Write-Host "  $msg" -ForegroundColor Red }

if (-not (Test-Path -LiteralPath $Manifest)) {
    throw "找不到清单文件：$Manifest"
}
$mf = Get-Content -LiteralPath $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json

# 上游要下载的文件（source != local）
$targets = @()
foreach ($f in $mf.files) {
    if ([string]$f.source -ne 'local') { $targets += $f }
}
if (-not $targets) { Write-Ok '清单里没有需要下载的上游文件。'; exit 0 }

# 每个 source 的镜像前缀
$sourceBases = @{}
foreach ($name in $mf.sources.PSObject.Properties.Name) {
    $s = $mf.sources.$name
    $bases = @()
    if ($s.raw_bases) { $bases += @($s.raw_bases) }
    if ($bases.Count -eq 0 -and $s.repository) {
        $bases += "https://raw.githubusercontent.com/$($s.repository)/$($s.ref)"
    }
    $sourceBases[$name] = $bases
}

New-Item -ItemType Directory -Force -Path $Dest | Out-Null
New-Item -ItemType Directory -Force -Path $Cache | Out-Null

# ---- 先算需要处理的文件 ----
$todo = @()
foreach ($f in $targets) {
    $rel = ([string]$f.path) -replace '/', '\'
    $out = Join-Path $Dest $rel
    $exists = Test-Path -LiteralPath $out
    $need = (-not $exists) -or $Update.IsPresent
    if ($OnlyMissing.IsPresent -and $exists) { $need = $false }
    if (-not $need) { continue }
    $todo += [pscustomobject]@{ Rel = $rel; Out = $out; Meta = $f; Exists = $exists }
}

if (-not $todo) {
    Write-Ok '上游文件都齐了，不需要下载。'
    exit 0
}

$totalSize = 0
foreach ($t in $todo) { if ($t.Meta.size) { $totalSize += [int64]$t.Meta.size } }
Write-Host ''
Write-Host ("补齐上游文件：{0} 个，约 {1:N1} MB" -f $todo.Count, ($totalSize / 1MB))
Write-Host ("  来源：{0}" -f $mf.sources.rime_ice.repository)
Write-Host ("  目标：{0}" -f $Dest)
if ($Offline) { Write-Host '  模式：仅用缓存（-Offline）' }
Write-Host ''

$failed = @()
$warned = 0
$i = 0

foreach ($t in $todo) {
    $i++
    $relDisp = $t.Rel -replace '\\', '/'
    $meta = $t.Meta
    $cacheFile = Join-Path $Cache ($relDisp -replace '/', '_')
    $prefix = ("[{0}/{1}]" -f $i, $todo.Count)

    # 1) 缓存命中？
    $got = $null
    if (Test-Path -LiteralPath $cacheFile) {
        $okCache = $true
        if ($meta.size -and (Get-Item -LiteralPath $cacheFile).Length -ne [int64]$meta.size) { $okCache = $false }
        if ($okCache) { $got = $cacheFile }
    }

    # 2) 联网下载
    if (-not $got -and -not $Offline) {
        $bases = $sourceBases[[string]$meta.source]
        foreach ($base in $bases) {
            if (-not $base) { continue }
            $url = $base.TrimEnd('/') + '/' + $relDisp
            for ($attempt = 1; $attempt -le 2; $attempt++) {
                try {
                    Write-Host ("{0} 下载 {1}" -f $prefix, $relDisp) -NoNewline
                    $sw = [Diagnostics.Stopwatch]::StartNew()
                    $ProgressPreference = 'SilentlyContinue'
                    Invoke-WebRequest -Uri $url -OutFile $cacheFile -UseBasicParsing -TimeoutSec 600
                    $sw.Stop()
                    $sz = (Get-Item -LiteralPath $cacheFile).Length
                    if ($meta.size -and $sz -ne [int64]$meta.size) {
                        throw ("大小不符：期望 {0}，实际 {1}" -f $meta.size, $sz)
                    }
                    $got = $cacheFile
                    Write-Host ("  ✓ {0:N1} MB  {1:N1}s" -f ($sz / 1MB), $sw.Elapsed.TotalSeconds) -ForegroundColor Green
                    break
                }
                catch {
                    Write-Host ("  x {0}" -f $_.Exception.Message) -ForegroundColor DarkYellow
                    if (Test-Path -LiteralPath $cacheFile) { Remove-Item -LiteralPath $cacheFile -Force -ErrorAction SilentlyContinue }
                    Start-Sleep -Milliseconds 400
                }
            }
            if ($got) { break }
        }
    }

    if (-not $got) {
        Write-Err2 ("{0} 失败：{1}" -f $prefix, $relDisp)
        $failed += $relDisp
        continue
    }

    # 3) 哈希校验（只警告）
    if ($meta.sha256) {
        $actual = (Get-FileHash -LiteralPath $got -Algorithm SHA256).Hash.ToLower()
        if ($actual -ne ([string]$meta.sha256).ToLower()) {
            Write-Warn2 ("      哈希与清单不同（上游可能已更新）：{0}" -f $relDisp)
            $warned++
        }
    }

    # 4) 落盘
    $dir = Split-Path -Parent $t.Out
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Copy-Item -LiteralPath $got -Destination $t.Out -Force
}

Write-Host ''
if ($failed.Count -gt 0) {
    Write-Err2 ("有 {0} 个文件没下下来：" -f $failed.Count)
    foreach ($f in $failed) { Write-Err2 "  - $f" }
    Write-Host ''
    Write-Host '  可以换个网络重试，或手动把文件放到对应位置后重新运行安装。' -ForegroundColor Yellow
    exit 1
}

Write-Ok ('全部完成：{0} 个文件就位。' -f $todo.Count)
if ($warned -gt 0) { Write-Warn2 ("{0} 个文件哈希与清单不同（上游有更新，已按最新内容安装）。" -f $warned) }
exit 0
