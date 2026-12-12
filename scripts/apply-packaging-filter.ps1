<#
.SYNOPSIS
    按 upstream\packaging.json 把「只在本机生效」的内容从暂存目录里剔掉。

.DESCRIPTION
    只改暂存副本（$StageDir\rime），不动仓库里的 rime/。

    对 packaging.json 里 exclude_dicts 列出的每个词库：
      · 删 domain_dicts\<name>.dict.yaml
      · 删 domain_dicts\sources\<name>.txt
      · 从 rime_ice.dict.yaml 里删掉它的挂载行（含被注释掉的）
      · 从 domain_dicts\registry.json 里删掉它的条目

    另外支持：
      · prune_comment_patterns：额外按正则删掉某些注释行（比如 "==== PRIORITY" 抬头）
      · exclude_paths：额外不放进包的路径（相对 rime\，可以是目录）

    最后做一次断言：被排除的词库名不应再出现在 rime_ice.dict.yaml 或 registry.json 里。

.PARAMETER StageDir
    打包暂存目录（里面要有 rime\ 子目录）。

.PARAMETER Packaging
    策略文件，默认 <仓库>\upstream\packaging.json。

.EXAMPLE
    .\scripts\apply-packaging-filter.ps1 -StageDir $stage
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$StageDir,
    [string]$Packaging
)

$ErrorActionPreference = 'Stop'

if (-not $Packaging) { $Packaging = Join-Path (Split-Path -Parent $PSScriptRoot) 'upstream\packaging.json' }
$rime = Join-Path $StageDir 'rime'
if (-not (Test-Path -LiteralPath $rime)) { throw "暂存目录里没有 rime\：$StageDir" }
if (-not (Test-Path -LiteralPath $Packaging)) {
    Write-Host '    没有 packaging.json，跳过过滤（所有词库都会进包）'
    exit 0
}

$pkg = Get-Content -LiteralPath $Packaging -Raw -Encoding UTF8 | ConvertFrom-Json
$names = @()
if ($pkg.PSObject.Properties.Name -contains 'exclude_dicts') { $names = @($pkg.exclude_dicts) }
$remarkPatterns = @()
if ($pkg.PSObject.Properties.Name -contains 'prune_comment_patterns') { $remarkPatterns = @($pkg.prune_comment_patterns) }
$extraPaths = @()
if ($pkg.PSObject.Properties.Name -contains 'exclude_paths') { $extraPaths = @($pkg.exclude_paths) }

$removed = @()

# ---- 词库文件与源词表 ----
foreach ($n in $names) {
    foreach ($rel in @("domain_dicts\$n.dict.yaml", "domain_dicts\sources\$n.txt")) {
        $f = Join-Path $rime $rel
        if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force; $removed += $rel }
    }
}

# ---- 主词库索引里的挂载行 ----
$mainDict = Join-Path $rime 'rime_ice.dict.yaml'
if ((Test-Path -LiteralPath $mainDict) -and ($names.Count -gt 0 -or $remarkPatterns.Count -gt 0)) {
    $patterns = @()
    foreach ($n in $names) { $patterns += ('domain_dicts/' + $n + '\b') }
    $patterns += $remarkPatterns
    $kept = @()
    $dropped = 0
    foreach ($line in [IO.File]::ReadAllLines($mainDict)) {
        $drop = $false
        foreach ($pat in $patterns) { if ($line -match $pat) { $drop = $true; break } }
        if ($drop) { $dropped++ } else { $kept += $line }
    }
    if ($dropped -gt 0) {
        [IO.File]::WriteAllLines($mainDict, $kept, (New-Object Text.UTF8Encoding($false)))
        $removed += ("rime_ice.dict.yaml 中 " + $dropped + " 行")
    }
}

# ---- registry 条目 ----
$regPath = Join-Path $rime 'domain_dicts\registry.json'
if ((Test-Path -LiteralPath $regPath) -and $names.Count -gt 0) {
    $reg = Get-Content -LiteralPath $regPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $before = @($reg.domains).Count
    $reg.domains = @(@($reg.domains) | Where-Object { $names -notcontains [string]$_.name })
    $after = @($reg.domains).Count
    if ($after -ne $before) {
        [IO.File]::WriteAllText($regPath, (($reg | ConvertTo-Json -Depth 8) + "`n"), (New-Object Text.UTF8Encoding($false)))
        $removed += ("registry 中 " + ($before - $after) + " 条")
    }
}

# ---- 额外排除路径 ----
foreach ($rel in $extraPaths) {
    $p = Join-Path $rime $rel
    if (Test-Path -LiteralPath $p) {
        Remove-Item -LiteralPath $p -Recurse -Force
        $removed += $rel
    }
}

# ---- 断言：被排除的名字不能残留在两个索引里 ----
$left = @()
if (Test-Path -LiteralPath $mainDict) {
    $txt = [IO.File]::ReadAllText($mainDict)
    foreach ($n in $names) { if ($txt -match ('domain_dicts/' + $n + '\b')) { $left += "rime_ice.dict.yaml 里还有 $n" } }
}
if (Test-Path -LiteralPath $regPath) {
    $txt = [IO.File]::ReadAllText($regPath)
    foreach ($n in $names) { if ($txt -match ('"name":\s*"' + $n + '"')) { $left += "registry.json 里还有 $n" } }
}
if ($left.Count -gt 0) {
    foreach ($l in $left) { Write-Host ("    ✗ " + $l) -ForegroundColor Red }
    throw '过滤后仍有残留，已中止打包。'
}

if ($removed.Count -gt 0) {
    Write-Host ("    打包过滤：" + ($removed -join '、'))
} else {
    Write-Host '    打包过滤：没有需要剔除的内容'
}
exit 0