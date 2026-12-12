<#
.SYNOPSIS
    词库一致性检查（打包前跑，防止「本机自建词库没进包」）。

.DESCRIPTION
    查三件事：

      1. 仓库内部自洽：挂载项 ↔ 词库文件 ↔ registry.json 是否对得上
      2. 本机与仓库是否同步：本机有、仓库没有的自定义词库（最容易丢的东西）
      3. 其它配置类文件有没有忘记导出

    退出码：0 = 可以打包；1 = 有问题，先处理（通常会提示跑 scripts\export.ps1）。

.PARAMETER RepoRoot
    仓库根目录，默认按脚本位置推断。

.PARAMETER LiveDir
    本机 Rime 用户目录。默认读小狼毫注册表，没读到就用 %APPDATA%\Rime。

.PARAMETER SkipLive
    只查仓库内部自洽，不比对本机（在 CI / 别人的机器上打包时用）。

.EXAMPLE
    .\scripts\preflight.ps1
    .\scripts\preflight.ps1 -SkipLive
#>
[CmdletBinding()]
param(
    [string]$RepoRoot,
    [string]$LiveDir,
    [switch]$SkipLive
)

$ErrorActionPreference = 'Stop'

if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $PSScriptRoot }
$RimeTree = Join-Path $RepoRoot 'rime'

$script:Problems = New-Object System.Collections.ArrayList
$script:Warnings = New-Object System.Collections.ArrayList

function Fail([string]$msg) { $null = $script:Problems.Add($msg); Write-Host ("  ✗ " + $msg) -ForegroundColor Red }
function Warn2([string]$msg) { $null = $script:Warnings.Add($msg); Write-Host ("  ! " + $msg) -ForegroundColor Yellow }
function Good([string]$msg) { Write-Host ("  ✓ " + $msg) -ForegroundColor Green }
function Head([string]$msg) { Write-Host ''; Write-Host ("── " + $msg + " " + ('─' * [Math]::Max(0, 56 - $msg.Length))) -ForegroundColor Cyan }

# ---------------------------------------------------------------- 基础
if (-not (Test-Path -LiteralPath $RimeTree)) { throw "找不到配置树：$RimeTree" }
$mainDict = Join-Path $RimeTree 'rime_ice.dict.yaml'
if (-not (Test-Path -LiteralPath $mainDict)) { throw "找不到主词库索引：$mainDict" }

function Get-Mounts([string]$file) {
    $active = New-Object System.Collections.ArrayList
    $commented = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $file)) { return [pscustomobject]@{ Active = $active; Commented = $commented } }
    foreach ($line in [IO.File]::ReadAllLines($file)) {
        if ($line -match '^\s*#\s*-\s*(?<m>domain_dicts/[A-Za-z0-9_\-]+)') {
            $null = $commented.Add($Matches['m'])
        } elseif ($line -match '^\s*-\s*(?<m>domain_dicts/[A-Za-z0-9_\-]+)') {
            $null = $active.Add($Matches['m'])
        }
    }
    return [pscustomobject]@{ Active = $active; Commented = $commented }
}

function Get-DictNames([string]$dir) {
    $names = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $dir)) { return $names }
    Get-ChildItem -LiteralPath $dir -Filter '*.dict.yaml' -File | ForEach-Object {
        $n = $_.Name -replace '\.dict\.yaml$', ''
        $null = $names.Add($n)
    }
    return $names
}

Write-Host ''
# 与 scripts/export.ps1 保持一致的「配置类文件」白名单
$script:IncludePatterns = @(
    '*.custom.yaml', '*.schema.yaml', '*.dict.yaml', '*.yaml', '*.txt', '*.json',
    'lua/*.lua', 'lua/*.db',
    'domain_dicts/*.dict.yaml', 'domain_dicts/**/*.txt', 'domain_dicts/**/*.md', 'domain_dicts/registry.json',
    'opencc/*.json', 'opencc/*.txt',
    'data/**/*.txt', 'data/**/*.json',
    'tools/*.py', 'tools/*.ps1', 'tools/*.mjs', 'docs/*.md', '*.md', 'moderation/*.json', 'moderation/*.md', 'moderation/**/*.json'
)
Write-Host '  leafysnap · 打包前检查' -ForegroundColor White
Write-Host ("  仓库：$RimeTree") -ForegroundColor DarkGray

# ---------------------------------------------------------------- 1. 仓库内部
Head '仓库内部一致性'

$repoMounts = Get-Mounts $mainDict
$repoDicts = Get-DictNames (Join-Path $RimeTree 'domain_dicts')

foreach ($m in $repoMounts.Active) {
    $file = Join-Path $RimeTree (($m -replace '/', '\') + '.dict.yaml')
    if (-not (Test-Path -LiteralPath $file)) {
        Fail ("挂载了 $m，但仓库里没有 " + (($m -replace '/', '\') + '.dict.yaml'))
    }
}
foreach ($d in $repoDicts) {
    $mount = "domain_dicts/$d"
    if (-not $repoMounts.Active.Contains($mount) -and -not $repoMounts.Commented.Contains($mount)) {
        Warn2 ("词库 $d 既没挂载也没写注释禁用（会不会是忘了？）")
    }
}

$regPath = Join-Path $RimeTree 'domain_dicts\registry.json'
if (Test-Path -LiteralPath $regPath) {
    $reg = Get-Content -LiteralPath $regPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $regNames = @{}
    foreach ($dom in $reg.domains) {
        $regNames[[string]$dom.name] = $dom
        $f = Join-Path $RimeTree ([string]$dom.file -replace '/', '\')
        if (-not (Test-Path -LiteralPath $f)) { Fail ("registry 登记了 $($dom.name)，但文件不存在：" + $dom.file) }
    }
    foreach ($d in $repoDicts) {
        if (-not $regNames.ContainsKey($d)) { Warn2 ("词库 $d 没有登记到 registry.json（import_dict.py list 里看不到）") }
    }
    Good ("registry 登记 $($reg.domains.Count) 组，词库文件 $($repoDicts.Count) 个")
} else {
    Warn2 '没有 domain_dicts/registry.json'
}

Good ("挂载项 " + $repoMounts.Active.Count + " 个，注释禁用的 " + $repoMounts.Commented.Count + " 个")

# ---------------------------------------------------------------- 2. 本机同步
if ($SkipLive) {
    Head '本机比对（已跳过 -SkipLive）'
} else {
    Head '本机配置是否都进了仓库'

    if (-not $LiveDir) {
        $regKey = 'HKCU:\Software\Rime\Weasel'
        try {
            $v = (Get-ItemProperty -Path $regKey -Name 'RimeUserDir' -ErrorAction Stop).RimeUserDir
            if ($v) { $LiveDir = $v }
        } catch { }
        if (-not $LiveDir) { $LiveDir = Join-Path $env:APPDATA 'Rime' }
    }

    if (-not (Test-Path -LiteralPath $LiveDir)) {
        Warn2 ("本机目录不存在，跳过比对：" + $LiveDir)
    } else {
        Write-Host ("  本机：$LiveDir") -ForegroundColor DarkGray

        $liveMounts = Get-Mounts (Join-Path $LiveDir 'rime_ice.dict.yaml')
        $liveDicts = Get-DictNames (Join-Path $LiveDir 'domain_dicts')

        # 本机独有的词库文件：最危险的情况
        $onlyLive = @()
        foreach ($d in $liveDicts) {
            if ($repoDicts -notcontains $d) { $onlyLive += $d }
        }
        if ($onlyLive.Count -gt 0) {
            Fail ("本机有 " + $onlyLive.Count + " 个自定义词库没进仓库：" + ($onlyLive -join '、') + "  → 先跑 .\scripts\export.ps1")
        }
        foreach ($m in $liveMounts.Active) {
            if ($repoMounts.Active -notcontains $m) {
                Fail ("本机挂载了 $m，但仓库没挂 → 打包后这个词库会失效")
            }
        }

        # 其它配置类文件：本机有、仓库没有
        $excludeNames = @('user.yaml', 'installation.yaml', 'rime.weasel.log', 'rime.weasel.prn', 'rime.weasel.json', 'Thumbs.db', '.DS_Store')
        $newFiles = @()
        Get-ChildItem -LiteralPath $LiveDir -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
            $rel = $_.FullName.Substring($LiveDir.Length + 1)
            $relSlash = $rel -replace '\\', '/'
            if ($relSlash -like '_backup-*' -or $relSlash -like '_leafysnap-backup-*' -or $relSlash -like 'build/*' -or $relSlash -like 'sync/*' -or $relSlash -like '*.userdb*') { return }
            if ($excludeNames -contains $_.Name -or $_.Name -like 'LICENSE-*') { return }
            if ($_.Name -like '*.log' -or $_.Name -like '*.bin' -or $_.Name -like '*.db') { return }
            $matched = $false
            foreach ($pat in $script:IncludePatterns) { if ($relSlash -like $pat) { $matched = $true; break } }
            if (-not $matched) { return }
            $repoFile = Join-Path $RimeTree ($rel -replace '/', '\')
            if (-not (Test-Path -LiteralPath $repoFile)) { $newFiles += $relSlash }
        }
        if ($newFiles.Count -gt 0) {
            Fail ("本机有 " + $newFiles.Count + " 个配置文件没进仓库：" + (($newFiles | Select-Object -First 6) -join '、') + $(if ($newFiles.Count -gt 6) { ' …' } else { '' }))
        }

        if ($onlyLive.Count -eq 0 -and $liveMounts.Active.Count -eq $repoMounts.Active.Count -and $newFiles.Count -eq 0) {
            Good '本机的词库与挂载都已在仓库里'
        }
    }
}

# ---------------------------------------------------------------- 结论
Write-Host ''
if ($script:Problems.Count -eq 0) {
    Write-Host ("  检查通过" + $(if ($script:Warnings.Count -gt 0) { "（$($script:Warnings.Count) 条提醒）" } else { '' })) -ForegroundColor Green
    exit 0
}
Write-Host ("  发现 $($script:Problems.Count) 个必须处理的问题：" ) -ForegroundColor Red
foreach ($p in $script:Problems) { Write-Host ("    · " + $p) -ForegroundColor Red }
Write-Host ''
Write-Host '  处理办法：' -ForegroundColor White
Write-Host '    .\scripts\export.ps1        # 把本机改动（含新建词库）同步回仓库'
Write-Host '    .\scripts\export.ps1 -DryRun  # 只想先看看'
Write-Host ''
exit 1
