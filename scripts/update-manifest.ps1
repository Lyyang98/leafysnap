<#
.SYNOPSIS
    重新生成 upstream/manifest.json（文件清单 + 大小 + sha256）。

.DESCRIPTION
    清单是仓库的「文件总表」：
      source = local     仓库自带、随仓库分发，永远不从网上覆盖
      source = rime_ice  来自雾凇拼音，精简模式下会自动下载补齐

    什么时候需要重新跑：
      * 增删了 rime/ 里的文件
      * 升级了上游文件
      * 改了上游来源地址 / 镜像

    脚本只读 rime/ 目录并写 manifest.json，不改任何配置。

.EXAMPLE
    .\scripts\update-manifest.ps1
    .\scripts\update-manifest.ps1 -LeafysnapVersion 1.1.0
#>
[CmdletBinding()]
param(
    [string]$RepoRoot,
    [string]$LeafysnapVersion = '1.0.0',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $PSScriptRoot }
$RimeDir = Join-Path $RepoRoot 'rime'
$OutFile = Join-Path $RepoRoot 'upstream\manifest.json'

if (-not (Test-Path -LiteralPath $RimeDir)) { throw "找不到配置树：$RimeDir" }

# ---------------------------------------------------------------- 上游文件表
# 明确的文件级清单：只有这里列出来的才允许从网上下载。
# 千万别把 *.custom.yaml / leafysnap.schema.yaml / symbols_v.yaml / rime_ice.dict.yaml
# 之类定制过的文件写进来，否则精简模式会把你的改动冲掉。
$UpstreamFiles = @(
    # ---- 根目录：方案与全局配置 ----
    'default.yaml'
    'rime_ice.schema.yaml'
    'melt_eng.dict.yaml'
    'melt_eng.schema.yaml'
    'radical_pinyin.dict.yaml'
    'radical_pinyin.schema.yaml'
    't9.schema.yaml'
    'double_pinyin.schema.yaml'
    'double_pinyin_abc.schema.yaml'
    'double_pinyin_flypy.schema.yaml'
    'double_pinyin_jiajia.schema.yaml'
    'double_pinyin_mspy.schema.yaml'
    'double_pinyin_sogou.schema.yaml'
    'double_pinyin_ziguang.schema.yaml'
    'weasel.yaml'
    'symbols_caps_v.yaml'
    # ---- 中文词库 ----
    'cn_dicts/8105.dict.yaml'
    'cn_dicts/base.dict.yaml'
    'cn_dicts/ext.dict.yaml'
    'cn_dicts/tencent.dict.yaml'
    'cn_dicts/others.dict.yaml'
    # ---- 英文词库 ----
    'en_dicts/en.dict.yaml'
    'en_dicts/en_ext.dict.yaml'
    'en_dicts/cn_en.txt'
    'en_dicts/cn_en_abc.txt'
    'en_dicts/cn_en_double_pinyin.txt'
    'en_dicts/cn_en_flypy.txt'
    'en_dicts/cn_en_jiajia.txt'
    'en_dicts/cn_en_mspy.txt'
    'en_dicts/cn_en_sogou.txt'
    'en_dicts/cn_en_ziguang.txt'
    # ---- Lua 脚本（en_assist / en_words / pinyin_syllables 是本仓库新增的，不在此列）----
    'lua/autocap_filter.lua'
    'lua/calc_translator.lua'
    'lua/cn_en_spacer.lua'
    'lua/convert_ar_num_to_zh.lua'
    'lua/corrector.lua'
    'lua/date_translator.lua'
    'lua/debuger.lua'
    'lua/en_spacer.lua'
    'lua/force_gc.lua'
    'lua/is_in_user_dict.lua'
    'lua/long_word_filter.lua'
    'lua/lunar.db'
    'lua/lunar.lua'
    'lua/number_translator.lua'
    'lua/pin_cand_filter.lua'
    'lua/reduce_english_filter.lua'
    'lua/search.lua'
    'lua/select_character.lua'
    'lua/t9_preedit.lua'
    'lua/unicode.lua'
    'lua/uuid.lua'
    'lua/v_filter.lua'
    # ---- OpenCC 词库 ----
    'opencc/emoji.json'
    'opencc/emoji.txt'
    'opencc/others.txt'
)

# 不希望被部署到用户目录的开发期文件（只影响清单，不影响磁盘）
$IgnorePatterns = @('__pycache__', '.pytest_cache', '.DS_Store', 'Thumbs.db', '*.pyc', '*.orig', '*.bak', '*.tmp')

# ---------------------------------------------------------------- 采集
$all = Get-ChildItem -LiteralPath $RimeDir -Recurse -File | Where-Object {
    $rel = $_.FullName.Substring($RimeDir.Length + 1)
    $skip = $false
    foreach ($p in $IgnorePatterns) {
        if ($rel -like "*$p*" -or $_.Name -like $p) { $skip = $true; break }
    }
    -not $skip
}

$upstreamSet = @{}
foreach ($u in $UpstreamFiles) { $upstreamSet[$u -replace '\\', '/'] = $true }

$entries = @()
$missingUpstream = @()
foreach ($u in $UpstreamFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $RimeDir ($u -replace '/', '\')))) { $missingUpstream += $u }
}

foreach ($f in $all) {
    $rel = $f.FullName.Substring($RimeDir.Length + 1) -replace '\\', '/'
    $isUpstream = $upstreamSet.ContainsKey($rel)
    $sha = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLower()
    $entries += [ordered]@{
        path   = $rel
        source = if ($isUpstream) { 'rime_ice' } else { 'local' }
        size   = [int64]$f.Length
        sha256 = $sha
    }
}
$entries = $entries | Sort-Object { $_['path'] }
$totalSize = [int64]0
foreach ($e in $entries) { $totalSize += [int64]$e['size'] }

$manifest = [ordered]@{
    schema_version    = 1
    leafysnap_version = $LeafysnapVersion
    generated_at      = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    note              = 'source=local 的文件随仓库分发；source=rime_ice 的文件属于上游雾凇拼音，精简模式下由 scripts/fetch-upstream.ps1 自动补齐。'
    sources           = [ordered]@{
        rime_ice = [ordered]@{
            title      = '雾凇拼音 rime-ice'
            repository = 'iDvel/rime-ice'
            ref        = 'main'
            license    = 'GPL-3.0'
            homepage   = 'https://github.com/iDvel/rime-ice'
            raw_bases  = @(
                'https://raw.githubusercontent.com/iDvel/rime-ice/main'
                'https://cdn.jsdelivr.net/gh/iDvel/rime-ice@main'
                'https://raw.gitmirror.com/iDvel/rime-ice/main'
                'https://gh-proxy.com/https://raw.githubusercontent.com/iDvel/rime-ice/main'
            )
        }
    }
    weasel            = [ordered]@{
        title          = '小狼毫 Weasel'
        repository     = 'rime/weasel'
        version        = '0.17.4'
        winget_id      = 'Rime.Weasel'
        installer_urls = @(
            'https://github.com/rime/weasel/releases/download/0.17.4/weasel-0.17.4.0-installer.exe'
            'https://gh-proxy.com/https://github.com/rime/weasel/releases/download/0.17.4/weasel-0.17.4.0-installer.exe'
            'https://ghfast.top/https://github.com/rime/weasel/releases/download/0.17.4/weasel-0.17.4.0-installer.exe'
        )
        installer_sha256 = 'cf509534a8f5f8af9c98ed7cbb8f135439f145a8cbe7e50ede42bb5b5ab45c29'
        homepage       = 'https://rime.im'
    }
    counts            = [ordered]@{
        total      = $entries.Count
        local      = @($entries | Where-Object { $_['source'] -eq 'local' }).Count
        upstream   = @($entries | Where-Object { $_['source'] -eq 'rime_ice' }).Count
        total_size = $totalSize
    }
    files             = $entries
}

if ($missingUpstream.Count -gt 0) {
    Write-Host ("注意：清单里登记的上游文件有 {0} 个不存在于 rime/：" -f $missingUpstream.Count) -ForegroundColor Yellow
    foreach ($m in $missingUpstream) { Write-Host "  - $m" -ForegroundColor Yellow }
    Write-Host '（精简模式下这些文件会被自动下载；如果你本意是精简仓库，可以忽略。）' -ForegroundColor Yellow
}

$json = $manifest | ConvertTo-Json -Depth 8
if ($DryRun) {
    Write-Host $json
} else {
    $dir = Split-Path -Parent $OutFile
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($OutFile, $json + "`n", (New-Object Text.UTF8Encoding($false)))
    Write-Host ("已写入 {0}" -f $OutFile) -ForegroundColor Green
    Write-Host ("  文件 {0} 个（本地 {1} / 上游 {2}），合计 {3:N1} MB" -f `
        $manifest.counts.total, $manifest.counts.local, $manifest.counts.upstream, ($manifest.counts.total_size / 1MB))
}
