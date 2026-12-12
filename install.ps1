<#
.SYNOPSIS
    leafysnap 一键安装：把本仓库的 Rime 配置部署到小狼毫（Weasel）。

.DESCRIPTION
    做的事情依次是：
      1. 检查仓库文件是否齐全（缺基础词库时按模式自动补齐）
      2. 检查 / 按需安装小狼毫
      3. 备份目标目录里会被覆盖的旧配置
      4. 把配置树复制到 %APPDATA%\Rime
      5. 调用 WeaselDeployer.exe /deploy 重新部署
      6. 可选自检（python tools\selfcheck.py）

    整个过程不会删除目标目录里的任何文件，也不会碰你的用户词库
    （*.userdb / sync / user.yaml 都保持原样）。

.PARAMETER Mode
    auto  默认。仓库齐全就离线安装；缺上游文件时自动从网上下载补齐。
    full  完全离线。要求所有文件都在仓库里，缺一个就报错（适合分发的「完整包」）。
    slim  精简。强制从上游补齐基础文件（适合仓库里没带大词库时）。

.PARAMETER Target
    部署到哪个目录。默认读小狼毫注册表里的用户目录，没读到就用 %APPDATA%\Rime。

.PARAMETER InstallWeasel
    小狼毫没安装时直接安装，不再询问。

.PARAMETER SkipWeasel
    跳过小狼毫的检查与安装（只复制配置）。

.PARAMETER NoDeploy
    只复制文件，不触发「重新部署」。

.PARAMETER NoBackup
    不备份旧配置（不建议）。

.PARAMETER NoVerify
    部署完不跑自检。

.PARAMETER Test
    部署完额外跑一次真实打字测试（tools\test_input.py，需要小狼毫的 rime.dll）。

.PARAMETER DryRun
    只打印将要做什么，不写任何文件。

.PARAMETER Force
    全程不询问，一律按默认答案继续。

.EXAMPLE
    .\install.ps1
    默认安装：缺什么补什么，装好就部署。

.EXAMPLE
    .\install.ps1 -Mode full -Force -NoVerify
    完全离线安装，不交互。

.EXAMPLE
    .\install.ps1 -Target D:\RimeTest -DryRun
    先看看会做什么。
#>
[CmdletBinding()]
param(
    [ValidateSet('auto', 'full', 'slim')]
    [string]$Mode = 'auto',
    [string]$Target,
    [switch]$InstallWeasel,
    [switch]$SkipWeasel,
    [switch]$NoDeploy,
    [switch]$NoBackup,
    [switch]$NoVerify,
    [switch]$Test,
    [switch]$WithGrammar,
    [switch]$DryRun,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------- 外观
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding = [Console]::OutputEncoding
} catch { }

$script:RepoRoot = $PSScriptRoot
$script:RimeTree = Join-Path $script:RepoRoot 'rime'
$script:ManifestPath = Join-Path $script:RepoRoot 'upstream\manifest.json'
$script:StageRoot = Join-Path $env:LOCALAPPDATA 'leafysnap\staging'
$script:LogDir = Join-Path $env:LOCALAPPDATA 'leafysnap\logs'
$script:StartTime = Get-Date
$script:Stats = [ordered]@{ Copied = 0; Same = 0; Backup = 0; Missing = 0 }
$stageDir = $null

function Write-Head([string]$text) {
    Write-Host ''
    Write-Host ("── " + $text + " " + ('─' * [Math]::Max(0, 62 - $text.Length))) -ForegroundColor Cyan
}
function Write-Step([string]$text) { Write-Host ("  · " + $text) }
function Write-Ok([string]$text) { Write-Host ("  ✓ " + $text) -ForegroundColor Green }
function Write-Warn2([string]$text) { Write-Host ("  ! " + $text) -ForegroundColor Yellow }
function Write-Fail([string]$text) { Write-Host ("  ✗ " + $text) -ForegroundColor Red }

function Format-Size([int64]$bytes) {
    if ($bytes -ge 1GB) { return ('{0:N1} GB' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N1} MB' -f ($bytes / 1MB)) }
    if ($bytes -ge 1KB) { return ('{0:N0} KB' -f ($bytes / 1KB)) }
    return ("$bytes B")
}

function Ask-YesNo([string]$question, [bool]$defaultYes) {
    if ($Force) { return $defaultYes }
    $hint = if ($defaultYes) { '[Y/n]' } else { '[y/N]' }
    while ($true) {
        Write-Host ("  ? $question $hint ") -NoNewline -ForegroundColor Cyan
        $ans = Read-Host
        if ([string]::IsNullOrWhiteSpace($ans)) { return $defaultYes }
        switch -Regex ($ans.Trim()) {
            '^(y|yes|是|好|嗯)$' { return $true }
            '^(n|no|否|不)$' { return $false }
            default { Write-Warn2 '请输入 y 或 n' }
        }
    }
}

# ---------------------------------------------------------------- 小狼毫探测
function Find-Weasel {
    $candidates = New-Object System.Collections.ArrayList

    function Add-Candidate([string]$dir, [string]$source) {
        if (-not $dir) { return }
        $dir = $dir.TrimEnd('\', '/')
        $deployer = Join-Path $dir 'WeaselDeployer.exe'
        if (-not (Test-Path -LiteralPath $deployer)) { return }
        $ver = $null
        if ($dir -match 'weasel-(\d+(?:\.\d+)+)') { $ver = $Matches[1] }
        $null = $candidates.Add([pscustomobject]@{
            InstallDir = $dir
            Deployer   = $deployer
            RimeDll    = (Join-Path $dir 'rime.dll')
            Version    = $ver
            Source     = $source
        })
    }

    # 1) 环境变量
    if ($env:WEASEL_DIR) { Add-Candidate $env:WEASEL_DIR 'environment' }

    # 2) 卸载表（NSIS 安装会登记）
    $uninstallRoots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($root in $uninstallRoots) {
        try {
            $items = Get-ItemProperty -Path $root -ErrorAction SilentlyContinue
        } catch { $items = $null }
        if (-not $items) { continue }
        foreach ($item in $items) {
            $name = [string]$item.DisplayName
            if ($name -notmatch 'Weasel|小狼毫') { continue }
            $us = [string]$item.UninstallString
            if ($us) {
                $exe = ($us -replace '"', '').Trim()
                $dir = Split-Path -Parent $exe
                $ver = [string]$item.DisplayVersion
                Add-Candidate $dir 'registry'
            }
        }
    }

    # 3) 常见安装位置
    $bases = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs')) |
        Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    foreach ($base in $bases) {
        $rimeDir = Join-Path $base 'Rime'
        if (Test-Path -LiteralPath $rimeDir) {
            Get-ChildItem -LiteralPath $rimeDir -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^weasel' } |
                ForEach-Object { Add-Candidate $_.FullName 'scan' }
        }
    }

    if ($candidates.Count -eq 0) { return $null }

    # 版本号高的优先
    $sorted = $candidates | Sort-Object -Property @{
        Expression = {
            if ($_.Version) {
                [version]((($_.Version -split '\.') + @('0', '0', '0', '0'))[0..3] -join '.')
            } else { [version]'0.0.0.0' }
        }
    } -Descending
    return ($sorted | Select-Object -First 1)
}

function Get-RimeUserDirFromRegistry {
    foreach ($key in @('HKCU:\Software\Rime\Weasel', 'HKLM:\Software\WOW6432Node\Rime\Weasel', 'HKLM:\Software\Rime\Weasel')) {
        try {
            $p = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
            if ($p -and $p.PSObject.Properties.Name -contains 'RimeUserDir') {
                $d = [string]$p.RimeUserDir
                if ($d -and $d.Trim()) { return $d }
            }
        } catch { }
    }
    return $null
}

function Install-WeaselAuto {
    param([string]$WingetId, [string[]]$Urls, [string]$Sha256)

    # 优先 winget：走微软的源，比 GitHub 稳
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget -and $WingetId) {
        Write-Step "尝试 winget install $WingetId"
        try {
            & winget install --id $WingetId -e --accept-source-agreements --accept-package-agreements --disable-interactivity 2>&1 |
                ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
            if ($LASTEXITCODE -eq 0) { Write-Ok 'winget 安装成功'; return $true }
            Write-Warn2 "winget 返回 $LASTEXITCODE，改用下载安装包"
        } catch {
            Write-Warn2 ("winget 失败：" + $_.Exception.Message)
        }
    }

    if (-not $Urls -or $Urls.Count -eq 0) {
        Write-Fail '没有可用的安装包地址'
        return $false
    }

    $cache = Join-Path $env:LOCALAPPDATA 'leafysnap\cache'
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    $exe = Join-Path $cache 'weasel-installer.exe'

    foreach ($url in $Urls) {
        if (-not $url) { continue }
        try {
            Write-Step ("下载安装包：" + $url)
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $url -OutFile $exe -UseBasicParsing -TimeoutSec 600
            break
        } catch {
            Write-Warn2 ("下载失败：" + $_.Exception.Message)
        }
    }
    if (-not (Test-Path -LiteralPath $exe)) {
        Write-Fail '安装包下载失败。请手动安装小狼毫：https://rime.im/download/'
        return $false
    }

    if ($Sha256) {
        $actual = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLower()
        if ($actual -ne $Sha256.ToLower()) {
            Write-Warn2 '安装包哈希与清单不一致（可能被镜像改写），已停止自动安装。'
            Write-Warn2 "请手动下载安装：https://github.com/rime/weasel/releases"
            return $false
        }
    }

    Write-Step '静默安装（可能需要管理员权限，UAC 会弹窗）'
    try {
        $p = Start-Process -FilePath $exe -ArgumentList '/S' -PassThru -Wait
        if ($p.ExitCode -ne 0) {
            Write-Warn2 ("安装程序返回 " + $p.ExitCode + "，可能已被取消")
        }
    } catch {
        Write-Warn2 ("运行安装包失败：" + $_.Exception.Message)
    }
    Start-Sleep -Seconds 2
    return $true
}

# ---------------------------------------------------------------- 主流程
$logFile = $null
$transcriptStarted = $false

try {
    Write-Host ''
    Write-Host '  leafysnap  ·  小狼毫输入法配置一键安装' -ForegroundColor White
    Write-Host '  雾凇拼音 + 中英混输 + 上屏联想 + 领域词库' -ForegroundColor DarkGray
    Write-Host ''

    # ---------- 0. 环境与清单 ----------
    Write-Head '检查环境'
    if ($PSVersionTable.PSVersion.Major -lt 5) {
        throw "需要 PowerShell 5.1 或更新版本（当前 $($PSVersionTable.PSVersion)）。"
    }
    Write-Ok ("PowerShell {0}" -f $PSVersionTable.PSVersion)

    if (-not (Test-Path -LiteralPath $script:RimeTree)) { throw "仓库不完整：找不到配置树 $script:RimeTree" }
    if (-not (Test-Path -LiteralPath $script:ManifestPath)) { throw "仓库不完整：找不到清单 $script:ManifestPath" }
    $manifest = Get-Content -LiteralPath $script:ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Ok ("清单版本 {0}，登记 {1} 个文件" -f $manifest.leafysnap_version, $manifest.files.Count)

    # ---------- 1. 目标目录 ----------
    $target = $Target
    if (-not $target) {
        $fromReg = Get-RimeUserDirFromRegistry
        if ($fromReg) {
            $target = $fromReg
            Write-Step "用小狼毫注册表里的用户目录：$target"
        } else {
            $target = Join-Path $env:APPDATA 'Rime'
        }
    }
    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($target)
    Write-Ok ("部署目标：$target")

    if (-not $DryRun) {
        New-Item -ItemType Directory -Force -Path $target | Out-Null
        # 日志目录写不了也不影响安装（比如受限的漫游配置），降级为不记录
        try {
            New-Item -ItemType Directory -Force -Path $script:LogDir | Out-Null
            $logFile = Join-Path $script:LogDir ("install-{0}.log" -f $script:StartTime.ToString('yyyyMMdd-HHmmss'))
            Start-Transcript -Path $logFile -Force | Out-Null
            $transcriptStarted = $true
        } catch {
            $logFile = $null
            $transcriptStarted = $false
        }
    }

    # ---------- 2. 文件齐全性 ----------
    Write-Head '检查配置树完整性'
    $missing = @()
    foreach ($f in $manifest.files) {
        $rel = ([string]$f.path) -replace '/', '\'
        if (-not (Test-Path -LiteralPath (Join-Path $script:RimeTree $rel))) {
            $missing += [pscustomobject]@{ Path = [string]$f.path; Source = [string]$f.source; Meta = $f }
        }
    }
    $missingUpstream = @($missing | Where-Object { $_.Source -ne 'local' })
    $missingLocal = @($missing | Where-Object { $_.Source -eq 'local' })

    if ($missing.Count -eq 0) {
        Write-Ok '完整，可以离线安装'
    } else {
        Write-Warn2 ("缺 {0} 个文件（其中上游 {1} 个）" -f $missing.Count, $missingUpstream.Count)
        if ($missingLocal.Count -gt 0) {
            foreach ($m in $missingLocal) { Write-Fail ("仓库缺文件：" + $m.Path) }
            throw '本地文件缺失，说明仓库不完整或清单过期（可运行 scripts\update-manifest.ps1 重新生成清单）。'
        }
        if ($Mode -eq 'full') {
            Write-Fail '当前是 full（完全离线）模式，但仓库缺少上游基础文件。'
            Write-Step '解决办法：'
            Write-Step '  a) 用完整包安装，或'
            Write-Step '  b) 去掉 -Mode full，让脚本自动下载，或'
            Write-Step '  c) 手动运行 scripts\fetch-upstream.ps1 -Dest .\rime'
            throw '文件不全，已停止。'
        }
        # auto / slim：补下载
        $stageDir = Join-Path $script:StageRoot $manifest.leafysnap_version
        try {
            New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
        } catch {
            $stageDir = Join-Path $env:TEMP ('leafysnap-staging\' + $manifest.leafysnap_version)
            New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
        }
        Write-Step ("从上游补齐到暂存目录：$stageDir")
        if ($DryRun) {
            Write-Step ("[DryRun] 将下载 {0} 个文件" -f $missingUpstream.Count)
        } else {
            $fetch = Join-Path $script:RepoRoot 'scripts\fetch-upstream.ps1'
            & $fetch -Dest $stageDir -Update
            $fetchFailed = $LASTEXITCODE
            if ($fetchFailed -ne 0) {
                throw '上游文件下载失败，安装中止。可换网络重试，或用完整包（-Mode full）。'
            }
            $stillMissing = 0
            foreach ($m in $missingUpstream) {
                $rel = ([string]$m.Path) -replace '/', '\'
                if (-not (Test-Path -LiteralPath (Join-Path $stageDir $rel))) { $stillMissing++ }
            }
            if ($stillMissing -gt 0) { throw ("补齐后仍缺 {0} 个上游文件。" -f $stillMissing) }
            Write-Ok '上游文件已补齐'
        }
    }

    # ---------- 3. 小狼毫 ----------
    Write-Head '检查小狼毫（Weasel）'
    $weasel = Find-Weasel
    if (-not $weasel -and -not $SkipWeasel) {
        Write-Warn2 '没检测到已安装的小狼毫'
        $wantInstall = $InstallWeasel.IsPresent -or (Ask-YesNo '现在自动安装小狼毫？' $true)
        if ($wantInstall -and -not $DryRun) {
            $urls = @()
            if ($manifest.weasel -and $manifest.weasel.installer_urls) { $urls = @($manifest.weasel.installer_urls) }
            $sha = $null
            if ($manifest.weasel -and $manifest.weasel.installer_sha256) { $sha = [string]$manifest.weasel.installer_sha256 }
            $wingetId = 'Rime.Weasel'
            if ($manifest.weasel -and $manifest.weasel.winget_id) { $wingetId = [string]$manifest.weasel.winget_id }
            $null = Install-WeaselAuto -WingetId $wingetId -Urls $urls -Sha256 $sha
            $weasel = Find-Weasel
        } elseif ($wantInstall -and $DryRun) {
            Write-Step '[DryRun] 将自动安装小狼毫'
        }
    }
    if ($weasel) {
        $verText = if ($weasel.Version) { $weasel.Version } else { '未知版本' }
        Write-Ok ("已安装：{0}（{1}）" -f $verText, $weasel.InstallDir)
    } elseif ($SkipWeasel) {
        Write-Warn2 '按 -SkipWeasel 跳过；文件仍会复制，但不会自动部署。'
    } else {
        Write-Warn2 '小狼毫仍未安装 —— 配置照常复制，装好后在托盘菜单点「重新部署」即可。'
        Write-Step '手动安装：https://rime.im/download/'
    }

    # ---------- 3.5 记录本机自有词库（安装包之外的要保住）----------
    $localDictSnapshot = Join-Path $env:TEMP ("leafysnap-local-dicts-{0}.json" -f $script:StartTime.ToString('yyyyMMdd-HHmmss'))
    $mergeScript = Join-Path $script:RepoRoot 'scripts\merge-local-dicts.ps1'
    if (-not $DryRun -and (Test-Path -LiteralPath $mergeScript) -and (Test-Path -LiteralPath $target)) {
        try { & $mergeScript -Action snapshot -TargetDir $target -SnapshotFile $localDictSnapshot | Out-Null } catch { }
    }

    # ---------- 4. 备份 ----------
    Write-Head '备份会被覆盖的旧配置'
    $backupDir = $null
    if ($NoBackup) {
        Write-Warn2 '按 -NoBackup 跳过备份'
    } else {
        $needBackup = @()
        foreach ($f in $manifest.files) {
            $rel = ([string]$f.path) -replace '/', '\'
            $dest = Join-Path $target $rel
            if (-not (Test-Path -LiteralPath $dest)) { continue }
            $src = Join-Path $script:RimeTree $rel
            if (-not (Test-Path -LiteralPath $src) -and $stageDir) {
                $src = Join-Path $stageDir $rel
            }
            if (-not (Test-Path -LiteralPath $src)) { continue }
            $h1 = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
            $h2 = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
            if ($h1 -ne $h2) { $needBackup += $rel }
        }
        if ($needBackup.Count -eq 0) {
            Write-Ok '没有需要覆盖的旧文件（全新安装或内容一致）'
        } else {
            $backupDir = Join-Path $target ('_leafysnap-backup-' + $script:StartTime.ToString('yyyyMMdd-HHmmss'))
            Write-Step ("备份 {0} 个旧文件到 {1}" -f $needBackup.Count, (Split-Path -Leaf $backupDir))
            if (-not $DryRun) {
                foreach ($rel in $needBackup) {
                    $src = Join-Path $target $rel
                    $dst = Join-Path $backupDir $rel
                    $dstParent = Split-Path -Parent $dst
                    if (-not (Test-Path -LiteralPath $dstParent)) { New-Item -ItemType Directory -Force -Path $dstParent | Out-Null }
                    Copy-Item -LiteralPath $src -Destination $dst -Force
                    $script:Stats.Backup++
                }
            }
            Write-Ok ("备份完成：" + $backupDir)
        }
    }

    # ---------- 5. 复制配置 ----------
    Write-Head '复制配置'
    $copied = 0; $same = 0; $bytes = [int64]0
    foreach ($f in $manifest.files) {
        $rel = ([string]$f.path) -replace '/', '\'
        $dest = Join-Path $target $rel
        $src = Join-Path $script:RimeTree $rel
        if (-not (Test-Path -LiteralPath $src) -and $stageDir) {
            $src = Join-Path $stageDir $rel
        }
        if (-not (Test-Path -LiteralPath $src)) {
            Write-Fail ("源文件不存在：" + $rel)
            $script:Stats.Missing++
            continue
        }
        $same_ = $false
        if (Test-Path -LiteralPath $dest) {
            if ((Get-Item -LiteralPath $dest).Length -eq (Get-Item -LiteralPath $src).Length) {
                $h1 = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
                $h2 = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
                $same_ = ($h1 -eq $h2)
            }
        }
        if ($same_) { $same++; $script:Stats.Same++; continue }
        if (-not $DryRun) {
            $destParent = Split-Path -Parent $dest
            if (-not (Test-Path -LiteralPath $destParent)) { New-Item -ItemType Directory -Force -Path $destParent | Out-Null }
            Copy-Item -LiteralPath $src -Destination $dest -Force
        }
        $copied++
        $script:Stats.Copied++
        $bytes += (Get-Item -LiteralPath $src).Length
    }
    Write-Ok ("写入 {0} 个文件（{1}），内容相同跳过 {2} 个" -f $copied, (Format-Size $bytes), $same)

    # ---------- 5.5 把包里没有的本机词库补回挂载与 registry ----------
    if (-not $DryRun -and (Test-Path -LiteralPath $localDictSnapshot) -and (Test-Path -LiteralPath $mergeScript)) {
        Write-Head '保留本机自有词库'
        & $mergeScript -Action apply -TargetDir $target -SnapshotFile $localDictSnapshot
    }

    # ---------- 5.6 万象语法模型（366 MB，默认不下载）----------
    if ($WithGrammar -and -not $DryRun) {
        Write-Head '下载万象语法模型'
        $fg = Join-Path $script:RepoRoot 'scripts\fetch-grammar.ps1'
        if (Test-Path -LiteralPath $fg) {
            & $fg -Target $target
            if ($LASTEXITCODE -ne 0) {
                Write-Warn2 '语法模型没下成；不影响打字，之后可手动运行 scripts\fetch-grammar.ps1'
            }
        } else {
            Write-Warn2 "找不到 scripts\fetch-grammar.ps1，跳过"
        }
    }

    # ---------- 6. 重新部署 ----------
    if ($NoDeploy) {
        Write-Head '跳过重新部署'
        Write-Warn2 '按 -NoDeploy 跳过。之后请在小狼毫托盘菜单点「重新部署」。'
    } elseif (-not $weasel) {
        Write-Head '跳过重新部署'
        Write-Warn2 '没有可用的 WeaselDeployer.exe。安装小狼毫后点「重新部署」即可。'
    } elseif ($DryRun) {
        Write-Head '重新部署'
        Write-Step '[DryRun] 将执行 WeaselDeployer.exe /deploy'
    } else {
        Write-Head '重新部署'
        Write-Step '首次部署要编译 40MB+ 词库，通常 1~3 分钟，请耐心等待……'
        $deployStart = Get-Date
        $prism = Join-Path $target 'build\leafysnap.prism.bin'
        $before = $null
        if (Test-Path -LiteralPath $prism) { $before = (Get-Item -LiteralPath $prism).LastWriteTimeUtc }
        try {
            $proc = Start-Process -FilePath $weasel.Deployer -ArgumentList '/deploy' -PassThru
            $finished = $proc.WaitForExit(300000)
            if ($finished) {
                try { Write-Step ("WeaselDeployer 退出码：" + $proc.ExitCode) } catch { }
            } else {
                Write-Warn2 '部署超过 300 秒仍未结束，已强制结束（之后可手动重新部署）'
                try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch { }
            }
        } catch {
            Write-Warn2 ("调用部署程序失败：" + $_.Exception.Message)
        }

        # 最多等 5 分钟，看 build 产物有没有刷新
        $deadline = (Get-Date).AddMinutes(5)
        $ok = $false
        while ((Get-Date) -lt $deadline) {
            if (Test-Path -LiteralPath $prism) {
                $after = (Get-Item -LiteralPath $prism).LastWriteTimeUtc
                if (-not $before -or $after -gt $before) { $ok = $true; break }
            }
            Start-Sleep -Seconds 2
        }
        if ($ok) {
            Write-Ok '部署完成，拼音索引已刷新'
        } else {
            Write-Warn2 '没看到新的部署产物，可能仍在后台编译，或部署报错。'
            Write-Step ("看日志：" + (Join-Path $target 'rime.weasel.log'))
        }
    }

    # ---------- 7. 自检 ----------
    if (-not $NoVerify) {
        Write-Head '自检'
        $py = Get-Command python -ErrorAction SilentlyContinue
        if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue }
        if (-not $py) {
            Write-Warn2 '没找到 Python，跳过自检（不影响输入法使用）'
            Write-Step '想自检可以装 Python 后运行：python tools\selfcheck.py'
        } elseif ($DryRun -or $NoDeploy) {
            Write-Step '[跳过] 未部署，自检没有意义'
        } else {
            $selfcheck = Join-Path $target 'tools\selfcheck.py'
            if (Test-Path -LiteralPath $selfcheck) {
                Write-Step 'python tools\selfcheck.py'
                & $py.Source $selfcheck 2>&1 | ForEach-Object { Write-Host ("    " + $_) }
                if ($LASTEXITCODE -eq 0) { Write-Ok '静态自检全部通过' }
                else { Write-Warn2 '自检有失败项，见上面的 [FAIL] 行' }
            }
            if ($Test) {
                $ti = Join-Path $target 'tools\test_input.py'
                if (Test-Path -LiteralPath $ti) {
                    Write-Step 'python tools\test_input.py（真实模拟打字）'
                    & $py.Source $ti 2>&1 | ForEach-Object { Write-Host ("    " + $_) }
                }
            }
        }
    }

    # ---------- 结束 ----------
    $elapsed = ((Get-Date) - $script:StartTime).TotalSeconds
    Write-Head '完成'
    Write-Host ("  用时 {0:N0} 秒 · 写入 {1} 个文件" -f $elapsed, $script:Stats.Copied)
    if ($backupDir) { Write-Host ("  旧配置备份：{0}" -f $backupDir) -ForegroundColor DarkGray }
    if ($logFile) { Write-Host ("  安装日志：  {0}" -f $logFile) -ForegroundColor DarkGray }
    Write-Host ''
    Write-Host '  下一步：' -ForegroundColor White
    Write-Host '    1. 如果输入法列表里还没有「小狼毫」：Win+I → 时间和语言 → 语言和区域 →'
    Write-Host '       中文(简体) → 添加键盘 → 小狼毫'
    Write-Host '    2. Win + 空格 切到小狼毫，直接打字试试'
    Write-Host '    3. F4 或 Ctrl+` 呼出方案选单（联想 / emoji / 简繁都在里面）'
    Write-Host '    4. 详细用法见 README.md 和 docs\使用手册.md'
    Write-Host ''
    if ($DryRun) {
        Write-Host '  （这是 DryRun，没有真的写入任何文件）' -ForegroundColor Yellow
        Write-Host ''
    }
    $exitCode = 0
    if ($script:Stats.Missing -gt 0) { $exitCode = 2 }
}
catch {
    Write-Host ''
    Write-Fail ('安装中止：' + $_.Exception.Message)
    Write-Host ''
    Write-Host '  排查建议：' -ForegroundColor White
    Write-Host '    · 检查网络（脚本会从 raw.githubusercontent.com 下载基础词库）'
    Write-Host '    · 换完整包安装：.\install.ps1 -Mode full'
    Write-Host '    · 看日志：%LOCALAPPDATA%\leafysnap\logs\'
    Write-Host ''
    $exitCode = 1
}
finally {
    if ($transcriptStarted) {
        try { Stop-Transcript | Out-Null } catch { }
    }
}

if ($env:LEAFYSNAP_PAUSE -eq '1') { $null = Read-Host '按回车退出' }
exit $exitCode
