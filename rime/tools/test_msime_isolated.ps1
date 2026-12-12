# 只留水杉、实测手误容错、再恢复语言列表
# ========================================
# 为什么要这么干：模拟 Win+Space 切换不可靠，"出中文"也无法区分是哪家输入法。
# 这里直接把语言列表里除水杉以外的输入法摘掉 → 任何中文输出只能来自水杉。

$ErrorActionPreference = "Stop"
$MSIME_TIP  = "0804:{E3062E9A-D834-4637-8958-ED8CFA427D01}{4D59B1B4-D503-44AE-9259-BAD9BB2778AB}"
$backupFile = Join-Path $env:TEMP "ime-tips-backup.json"

# ---------- 1. 备份当前语言列表 ----------
$orig = Get-WinUserLanguageList
$origJson = $orig | ForEach-Object {
    [pscustomobject]@{ Tag = $_.LanguageTag; Tips = @($_.InputMethodTips) }
}
$origJson | ConvertTo-Json -Depth 5 | Set-Content $backupFile -Encoding utf8
Write-Host "已备份语言列表到 $backupFile"
$origJson | ForEach-Object { Write-Host ("  备份 {0}: {1}" -f $_.Tag, ($_.Tips -join ", ")) }

function Restore-Tips {
    $saved = Get-Content $backupFile -Raw | ConvertFrom-Json
    $new = New-WinUserLanguageList ($saved[0].Tag)
    $new[0].InputMethodTips.Clear()
    foreach ($t in $saved[0].Tips) { $new[0].InputMethodTips.Add($t) }
    for ($i = 1; $i -lt $saved.Count; $i++) {
        $l = New-WinUserLanguageList ($saved[$i].Tag)
        $l[0].InputMethodTips.Clear()
        foreach ($t in $saved[$i].Tips) { $l[0].InputMethodTips.Add($t) }
        $new.Add($l[0])
    }
    Set-WinUserLanguageList $new -Force
    Start-Sleep -Milliseconds 800
    Write-Host "已恢复语言列表："
    Get-WinUserLanguageList | ForEach-Object { Write-Host ("  {0}: {1}" -f $_.LanguageTag, (@($_.InputMethodTips) -join ", ")) }
}

try {
    # ---------- 2. 只留水杉 ----------
    $list = New-WinUserLanguageList "en-US"
    $list[0].InputMethodTips.Clear()
    $list[0].InputMethodTips.Add("0409:00000409")
    $zh = New-WinUserLanguageList "zh-Hans-CN"
    $zh[0].InputMethodTips.Clear()
    $zh[0].InputMethodTips.Add($MSIME_TIP)
    $list.Add($zh[0])
    Set-WinUserLanguageList $list -Force
    Start-Sleep -Seconds 1
    Write-Host "`n已切换为「只留水杉」："
    Get-WinUserLanguageList | ForEach-Object { Write-Host ("  {0}: {1}" -f $_.LanguageTag, (@($_.InputMethodTips) -join ", ")) }

    # ---------- 3. 准备记事本与按键 ----------
    Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices; using System.Text;
public static class KT {
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static void Key(byte vk){ keybd_event(vk,0,0,UIntPtr.Zero); keybd_event(vk,0,2,UIntPtr.Zero); }
  public static void Combo(byte m, byte k){ keybd_event(m,0,0,UIntPtr.Zero); keybd_event(k,0,0,UIntPtr.Zero); keybd_event(k,0,2,UIntPtr.Zero); keybd_event(m,0,2,UIntPtr.Zero); }
}
"@
    $np = Get-Process notepad -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $np) { Start-Process notepad | Out-Null; Start-Sleep -Seconds 2; $np = Get-Process notepad | Select-Object -First 1 }
    [KT]::SetForegroundWindow($np.MainWindowHandle) | Out-Null
    Start-Sleep -Milliseconds 600
    $savedClip = ""; try { $savedClip = Get-Clipboard -Raw -ErrorAction SilentlyContinue } catch {}

    function AskText([string]$seq) {
        [KT]::Combo(0x11,0x41); Start-Sleep -Milliseconds 90
        [KT]::Key(0x2E); Start-Sleep -Milliseconds 130
        $ms = Get-Process -Name MetasequoiaImeServer -ErrorAction SilentlyContinue | Select-Object -First 1
        $wl = Get-Process -Name WeaselServer -ErrorAction SilentlyContinue | Select-Object -First 1
        $a0 = if ($ms) { $ms.TotalProcessorTime.TotalMilliseconds } else { 0 }
        $b0 = if ($wl) { $wl.TotalProcessorTime.TotalMilliseconds } else { 0 }
        foreach ($c in $seq.ToCharArray()) { [KT]::Key([byte][char]([char]::ToUpper($c))); Start-Sleep -Milliseconds 65 }
        Start-Sleep -Milliseconds 250
        [KT]::Key(0x20); Start-Sleep -Milliseconds 450
        [KT]::Key(0x1B); Start-Sleep -Milliseconds 120
        [KT]::Combo(0x11,0x41); Start-Sleep -Milliseconds 100
        [KT]::Combo(0x11,0x43); Start-Sleep -Milliseconds 250
        $txt = ([string](Get-Clipboard -Raw -ErrorAction SilentlyContinue)).Trim()
        $ms2 = Get-Process -Name MetasequoiaImeServer -ErrorAction SilentlyContinue | Select-Object -First 1
        $wl2 = Get-Process -Name WeaselServer -ErrorAction SilentlyContinue | Select-Object -First 1
        $da = if ($ms2) { $ms2.TotalProcessorTime.TotalMilliseconds - $a0 } else { 0 }
        $db = if ($wl2) { $wl2.TotalProcessorTime.TotalMilliseconds - $b0 } else { 0 }
        return [pscustomobject]@{ Text = $txt; Mscpu = [math]::Round($da, 0); Wlcpu = [math]::Round($db, 0) }
    }

    # ---------- 4. 正对照（先确保真的切到水杉）----------
    $ctrl = $null
    for ($try = 0; $try -lt 4; $try++) {
        $ctrl = AskText "nihao"
        Write-Host ("正对照[{0}] nihao → 「{1}」  (水杉 CPU {2}ms / 小狼毫 CPU {3}ms)" -f $try, $ctrl.Text, $ctrl.Mscpu, $ctrl.Wlcpu)
        if ($ctrl.Text -match '[\u4e00-\u9fff]') { break }
        # 没出中文 → 用 Win+Space 把激活的输入法切到水杉
        [KT]::Combo(0x5B, 0x20)
        Start-Sleep -Milliseconds 1200
        $ctrl = $null
    }
    if (-not $ctrl -or $ctrl.Text -notmatch '[\u4e00-\u9fff]') { throw "只留水杉时仍打不出中文，放弃（避免把'没激活'当成'水杉不行'）" }
    Write-Host "✅ 正对照通过：水杉确实在接管输入`n"

    # ---------- 5. 用例 ----------
    $cases = @(
        @{ k = "zheshixindeyitian";  d = "正确写法" },
        @{ k = "zheshixnideyitian";  d = "xin 打反成 xni" },
        @{ k = "shagnban";           d = "shang 打反成 shagn" },
        @{ k = "jintiann";           d = "多打一个 n" },
        @{ k = "hintian";            d = "h→j 错键" },
        @{ k = "zhidaoo";            d = "多打 o" },
        @{ k = "zhonghguo";          d = "多打 h" },
        @{ k = "zheshixinideyitian"; d = "多打 i（xini）" },
        @{ k = "zheshixideyitian";   d = "漏 n（xi）" },
        @{ k = "zheshixindeiyitian"; d = "跨音节 deyi→deiy" },
        @{ k = "wozaixiangyige";     d = "漏 i（yge）" }
    )
    $rows = @()
    foreach ($c in $cases) {
        $r = AskText $c.k
        $rows += [pscustomobject]@{
            输入 = $c.k; 说明 = $c.d; 上屏 = $r.Text
            水杉CPU = $r.Mscpu; 小狼毫CPU = $r.Wlcpu
        }
        Start-Sleep -Milliseconds 150
    }
    try { Set-Clipboard -Value $savedClip } catch {}
    $rows | Format-Table -AutoSize -Wrap
}
finally {
    Restore-Tips
}
