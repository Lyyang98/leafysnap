<#
.SYNOPSIS
    下载万象语法模型（wanxiang-lts-zh-hans.gram，约 366 MB）。

.DESCRIPTION
    这个文件太大（366 MB），既不能进 git 仓库，也不进安装包，所以单独按需下载。

    · 已经存在且 sha256 对得上：直接跳过
    · 支持多镜像逐个重试（GitHub 直连 → gh-proxy → ghfast → ghproxy.net）
    · 下载后校验大小与 sha256，不符就删掉重试
    · 默认下载到小狼毫的用户目录（配置目录根），也就是 schema 里 grammar/language 找的位置

    模型来源：amzxyz/rime-wanxiang-data 的 LTS release，许可 CC BY 4.0。

.PARAMETER Target
    下载到哪个目录，默认读小狼毫注册表里的用户目录，否则 %APPDATA%\Rime。

.PARAMETER Force
    已有文件也重新下载。

.PARAMETER Force      重新下载
.PARAMETER KeepBroken 校验失败也保留文件（排查用）

.EXAMPLE
    .\scripts\fetch-grammar.ps1
    .\scripts\fetch-grammar.ps1 -Force
#>
[CmdletBinding()]
param(
    [string]$Target,
    [switch]$Force,
    [switch]$KeepBroken
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ExtPath = Join-Path $RepoRoot 'upstream\external.json'

function Say([string]$t) { Write-Host ("  " + $t) }

if (-not (Test-Path -LiteralPath $ExtPath)) { throw "找不到上游清单：$ExtPath" }
$ext = Get-Content -LiteralPath $ExtPath -Raw -Encoding UTF8 | ConvertFrom-Json
$asset = @($ext.assets) | Where-Object { $_.name -like '*.gram' } | Select-Object -First 1
if (-not $asset) { throw 'external.json 里没有 .gram 资产' }

if (-not $Target) {
    try {
        $v = (Get-ItemProperty -Path 'HKCU:\Software\Rime\Weasel' -Name 'RimeUserDir' -ErrorAction Stop).RimeUserDir
        if ($v) { $Target = $v }
    } catch { }
    if (-not $Target) { $Target = Join-Path $env:APPDATA 'Rime' }
}
$dest = Join-Path $Target ([string]$asset.dest)
$size = [int64]$asset.size
$sha = ([string]$asset.sha256).ToLower()

Say ("目标：$dest")
Say ("期望：{0:N0} MB  sha256 {1}" -f ($size / 1MB), $sha.Substring(0, 16) + '…')

if ((Test-Path -LiteralPath $dest) -and (-not $Force)) {
    $len = (Get-Item -LiteralPath $dest).Length
    if ($len -eq $size) {
        Say '已存在，校验 sha256…'
        $h = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLower()
        if ($h -eq $sha) { Say '✓ 校验通过，无需下载'; exit 0 }
        Say '✗ sha256 不符，重新下载'
    } else {
        Say ("已存在但大小不对（{0:N0} MB），重新下载" -f ($len / 1MB))
    }
}

New-Item -ItemType Directory -Force -Path $Target | Out-Null
$tmp = $dest + '.part'
$ok = $false

foreach ($url in @($asset.urls)) {
    if (-not $url) { continue }
    Say ("下载：" + $url)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $ProgressPreference = 'SilentlyContinue'
        $old = $ProgressPreference
        try {
            Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec 3600
        } finally { $ProgressPreference = $old }
        $sw.Stop()
        $len = (Get-Item -LiteralPath $tmp).Length
        Say ("  收到 {0:N0} MB，用时 {1:N0} 秒" -f ($len / 1MB), $sw.Elapsed.TotalSeconds)
        if ($len -ne $size) { throw ("大小不符：期望 {0}，实际 {1}" -f $size, $len) }
        Say '  校验 sha256…'
        $h = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLower()
        if ($h -ne $sha) { throw ("sha256 不符：期望 {0}，实际 {1}" -f $sha, $h) }
        Move-Item -LiteralPath $tmp -Destination $dest -Force
        $ok = $true
        break
    } catch {
        Say ("  ✗ " + $_.Exception.Message)
        if (-not $KeepBroken) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 500
    }
}

if (-not $ok) {
    Write-Host ''
    Write-Host '  自动下载失败。可以手动下载后放到：' -ForegroundColor Yellow
    Write-Host ("    " + $dest) -ForegroundColor Yellow
    Write-Host ("  地址：" + $asset.urls[0]) -ForegroundColor Yellow
    Write-Host '  放到位置后重新部署即可；没有这个文件也能正常打字，只是没有长句语法排序。' -ForegroundColor Yellow
    exit 1
}

Say '✓ 万象语法模型就位'
exit 0