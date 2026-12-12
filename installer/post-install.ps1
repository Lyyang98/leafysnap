<#
.SYNOPSIS
    安装后的部署步骤（由 setup.exe 在文件复制完成后调用）。

.DESCRIPTION
    1. 核对安装目录是否就是小狼毫当前使用的用户目录
    2. 找小狼毫；没装且允许时用 winget 装一个
    3. 调 WeaselDeployer.exe /deploy 重新部署，等 build 产物刷新
    4. 有 Python 就跑一遍 tools\selfcheck.py

    退出码：
      0  部署完成
      3  没装小狼毫（配置已就位）
      4  安装目录与小狼毫配置目录不一致，未自动部署
      1  部署失败（看日志）
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$TargetDir,
    [switch]$InstallWeasel,
    [string]$Log
)

$ErrorActionPreference = 'Continue'

# 控制台是 cmd 拉起来的，这里自己把输出编码设成 UTF-8，中文才不会乱码
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding = [Console]::OutputEncoding
} catch { }

if (-not $Log) {
    $here = Split-Path -Parent $PSCommandPath
    if (-not $here) { $here = $env:LOCALAPPDATA + '\leafysnap' }
    $Log = Join-Path $here ("deploy-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
}

$script:LogPath = $Log
function Say([string]$text) {
    if (-not $script:LogPath) { return }
    try { Add-Content -LiteralPath $script:LogPath -Value $text -Encoding UTF8 } catch { }
}

function Normalize-Dir([string]$p) {
    if (-not $p) { return '' }
    try { $p = [IO.Path]::GetFullPath($p) } catch { }
    return $p.TrimEnd('\', '/').ToLowerInvariant()
}

function Get-RegisteredUserDir {
    $keys = @(
        @('HKCU', 'Software\Rime\Weasel'),
        @('HKLM32', 'Software\Rime\Weasel'),
        @('HKLM', 'Software\Rime\Weasel')
    )
    foreach ($k in $keys) {
        try {
            switch ($k[0]) {
                'HKCU'   { $val = (Get-ItemProperty -Path ('HKCU:\' + $k[1]) -Name 'RimeUserDir' -ErrorAction Stop).RimeUserDir }
                'HKLM32' { $val = (Get-ItemProperty -Path ('HKLM:\SOFTWARE\WOW6432Node\' + ($k[1] -replace '^Software\\', '')) -Name 'RimeUserDir' -ErrorAction Stop).RimeUserDir }
                'HKLM'   { $val = (Get-ItemProperty -Path ('HKLM:\' + $k[1]) -Name 'RimeUserDir' -ErrorAction Stop).RimeUserDir }
            }
            if ($val) { return [string]$val }
        } catch { }
    }
    return $null
}

function Find-Weasel {
    $cands = New-Object System.Collections.ArrayList

    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($root in $roots) {
        $items = $null
        try { $items = Get-ItemProperty -Path $root -ErrorAction SilentlyContinue } catch { }
        if (-not $items) { continue }
        foreach ($item in $items) {
            if ([string]$item.DisplayName -notmatch 'Weasel|小狼毫') { continue }
            $us = [string]$item.UninstallString
            if (-not $us) { continue }
            $dir = Split-Path -Parent (($us -replace '"', '').Trim())
            if ($dir -and (Test-Path -LiteralPath (Join-Path $dir 'WeaselDeployer.exe'))) { $null = $cands.Add($dir) }
        }
    }

    $bases = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs')) |
        Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    foreach ($base in $bases) {
        $rimeDir = Join-Path $base 'Rime'
        if (-not (Test-Path -LiteralPath $rimeDir)) { continue }
        Get-ChildItem -LiteralPath $rimeDir -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^weasel' } |
            ForEach-Object {
                if (Test-Path -LiteralPath (Join-Path $_.FullName 'WeaselDeployer.exe')) { $null = $cands.Add($_.FullName) }
            }
    }

    if ($cands.Count -eq 0) { return $null }

    $sorted = $cands | Sort-Object -Property @{
        Expression = {
            if ($_ -match 'weasel-(\d+(?:\.\d+)*)') {
                [version]((($Matches[1] -split '\.') + @('0', '0', '0', '0'))[0..3] -join '.')
            } else { [version]'0.0.0.0' }
        }
    } -Descending
    return ($sorted | Select-Object -First 1)
}

try {
    if (-not (Test-Path -LiteralPath $TargetDir)) {
        Say "ERROR: 目标目录不存在：$TargetDir"
        exit 1
    }

    # ---- 1. 安装目录必须是小狼毫真正在读的那个 ----
    $regDir = Get-RegisteredUserDir
    $effective = $regDir
    if (-not $effective) { $effective = Join-Path $env:APPDATA 'Rime' }
    Say ("INFO: 小狼毫配置目录 = {0}" -f $effective)
    Say ("INFO: 本次安装目录 = {0}" -f $TargetDir)
    if ((Normalize-Dir $effective) -ne (Normalize-Dir $TargetDir)) {
        Say "WARN: 两个目录不一致，跳过自动部署（否则部署的会是另一个目录）"
        exit 4
    }

    # ---- 2. 小狼毫 ----
    $weaselDir = Find-Weasel
    Say ("INFO: 小狼毫目录 = " + $(if ($weaselDir) { $weaselDir } else { '(未找到)' }))

    if (-not $weaselDir -and $InstallWeasel) {
        $winget = Get-Command winget -ErrorAction SilentlyContinue
        if ($winget) {
            Say "INFO: 用 winget 安装小狼毫"
            & winget install --id Rime.Weasel -e --accept-source-agreements --accept-package-agreements --disable-interactivity 2>&1 |
                ForEach-Object { Say ("  winget: " + $_) }
            Start-Sleep -Seconds 2
            $weaselDir = Find-Weasel
            Say ("INFO: 装完后再找 = " + $(if ($weaselDir) { $weaselDir } else { '(仍未找到)' }))
        } else {
            Say "WARN: 没有 winget，无法自动安装小狼毫"
        }
    }

    if (-not $weaselDir) {
        Say "WARN: 未安装小狼毫，跳过自动部署"
        exit 3
    }

    # ---- 2.5 把包里没有的本机词库补回挂载与 registry ----
    $merge = Join-Path (Split-Path -Parent $PSCommandPath) 'merge-local-dicts.ps1'
    $snapFile = Join-Path $env:LOCALAPPDATA 'leafysnap\local-dicts.json'
    if ((Test-Path -LiteralPath $merge) -and (Test-Path -LiteralPath $snapFile)) {
        try {
            $mergeOut = & $merge -Action apply -TargetDir $TargetDir -SnapshotFile $snapFile 2>&1
            foreach ($line in $mergeOut) { Say ("  merge: " + $line) }
        } catch {
            Say ("WARN: 合并本机词库失败：" + $_.Exception.Message)
        }
    }

    # ---- 2.6 万象语法模型（安装器里勾了才下）----
    $wantGram = Join-Path $env:LOCALAPPDATA 'leafysnap\want-grammar.txt'
    $fetchGram = Join-Path (Split-Path -Parent $PSCommandPath) 'fetch-grammar.ps1'
    if ((Test-Path -LiteralPath $wantGram) -and (Test-Path -LiteralPath $fetchGram)) {
        $flag = (Get-Content -LiteralPath $wantGram -Raw -ErrorAction SilentlyContinue).Trim()
        if ($flag -eq '1') {
            Say 'INFO: 下载万象语法模型（约 366 MB，可能要好几分钟）'
            try {
                $out = & $fetchGram -Target $TargetDir 2>&1
                foreach ($line in $out) { Say ("  grammar: " + $line) }
            } catch { Say ("WARN: 语法模型下载失败：" + $_.Exception.Message) }
        }
    }

    # ---- 3. 重新部署 ----
    $deployer = Join-Path $weaselDir 'WeaselDeployer.exe'
    $prism = Join-Path $TargetDir 'build\leafysnap.prism.bin'
    $before = $null
    if (Test-Path -LiteralPath $prism) { $before = (Get-Item -LiteralPath $prism).LastWriteTimeUtc }

    Say ("INFO: 执行 {0} /deploy" -f $deployer)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $finished = $false
    try {
        # 不给 -WindowStyle Hidden：部署器在隐藏窗口下出现过卡死，正常窗口几秒就完成
        $proc = Start-Process -FilePath $deployer -ArgumentList '/deploy' -PassThru
        $finished = $proc.WaitForExit(300000)
        $sw.Stop()
        if ($finished) {
            Say ("INFO: WeaselDeployer 退出码 {0}，耗时 {1:N1} 秒" -f $proc.ExitCode, $sw.Elapsed.TotalSeconds)
        } else {
            Say ("WARN: 部署超过 300 秒仍未结束，结束该进程（耗时 {0:N1} 秒）" -f $sw.Elapsed.TotalSeconds)
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch { }
        }
    } catch {
        Say ("ERROR: 调用部署程序失败：" + $_.Exception.Message)
        exit 1
    }

    $deadline = (Get-Date).AddMinutes(5)
    $ok = $false
    while ((Get-Date) -lt $deadline) {
        if (Test-Path -LiteralPath $prism) {
            $after = (Get-Item -LiteralPath $prism).LastWriteTimeUtc
            if (-not $before -or $after -gt $before) { $ok = $true; break }
        }
        Start-Sleep -Seconds 2
    }
    if ($ok) { Say "INFO: 部署产物已刷新" } else { Say "WARN: 没看到新的部署产物，可能仍在后台编译" }

    # ---- 4. 自检 ----
    $py = Get-Command python -ErrorAction SilentlyContinue
    $selfcheck = Join-Path $TargetDir 'tools\selfcheck.py'
    if ($py -and (Test-Path -LiteralPath $selfcheck)) {
        Say "INFO: 运行 tools\selfcheck.py"
        try {
            $out = & $py.Source $selfcheck 2>&1
            foreach ($line in $out) { Say ("  selfcheck: " + $line) }
            Say ("INFO: selfcheck 退出码 " + $LASTEXITCODE)
        } catch {
            Say ("WARN: selfcheck 执行失败：" + $_.Exception.Message)
        }
    } else {
        Say "INFO: 没有 Python，跳过自检"
    }

    if ($ok) { exit 0 }
    if (-not $finished) { exit 5 }
    exit 1
}
catch {
    Say ("ERROR: 部署步骤异常：" + $_.Exception.Message)
    exit 1
}
