# 输入法端到端延时对比（水杉 vs 小狼毫）
# ======================================
# 方法：向记事本逐键发送 'n'，用 Stopwatch 轮询「该输入法进程的可见候选窗是否出现」，
#       按键 → 候选窗可见 = 端到端延时。两边同一方法、同一窗口、同一按键。
#
# 用法： powershell -ExecutionPolicy Bypass -File tools\ime_latency_compare.ps1
#         powershell -ExecutionPolicy Bypass -File tools\ime_latency_compare.ps1 -Samples 30

param(
    [int]$Samples = 20,
    [int]$TimeoutMs = 3000,
    [switch]$NoSwitch          # 只测当前激活的那个输入法
)

if (-not ("ImeLat" -as [type])) {
Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class ImeLat {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);

    const uint GW_OWNER = 4;

    public static string Sig(uint pid) {
        var sb = new StringBuilder();
        EnumWindows((h, l) => {
            uint wpid;
            GetWindowThreadProcessId(h, out wpid);
            if (wpid == pid && IsWindowVisible(h) && GetWindow(h, GW_OWNER) == IntPtr.Zero)
                sb.Append(h.ToInt64().ToString("x")).Append(',');
            return true;
        }, IntPtr.Zero);
        return sb.ToString();
    }

    public static void Key(byte vk) {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        keybd_event(vk, 0, 2, UIntPtr.Zero);
    }

    public static void Combo(byte a, byte b) {
        keybd_event(a, 0, 0, UIntPtr.Zero);
        keybd_event(b, 0, 0, UIntPtr.Zero);
        keybd_event(b, 0, 2, UIntPtr.Zero);
        keybd_event(a, 0, 2, UIntPtr.Zero);
    }

    public static double Measure(uint pid, byte vk, int timeoutMs) {
        Key(0x1B);
        Thread.Sleep(120);
        string before = Sig(pid);
        var sw = Stopwatch.StartNew();
        Key(vk);
        while (sw.ElapsedMilliseconds < timeoutMs) {
            if (Sig(pid) != before) return sw.Elapsed.TotalMilliseconds;
            Thread.SpinWait(200);
        }
        return -1;
    }

    public static string Title() {
        var sb = new StringBuilder(512);
        GetWindowText(GetForegroundWindow(), sb, sb.Capacity);
        return sb.ToString();
    }
}
"@
}

function Get-ImeProc([string]$name) {
    Get-Process -Name $name -ErrorAction SilentlyContinue | Select-Object -First 1
}

# 判断谁在接管输入：打一个 n，看谁冒出可见候选窗
function Detect-Active {
    $ms = Get-ImeProc "MetasequoiaImeServer"
    $wl = Get-ImeProc "WeaselServer"
    [ImeLat]::Key(0x1B); Start-Sleep -Milliseconds 150
    [ImeLat]::Key(0x4E)
    Start-Sleep -Milliseconds 800
    $msN = if ($ms) { ([ImeLat]::Sig([uint32]$ms.Id)).Length } else { 0 }
    $wlN = if ($wl) { ([ImeLat]::Sig([uint32]$wl.Id)).Length } else { 0 }
    [ImeLat]::Key(0x1B)
    if ($msN -gt 0) { return "MetasequoiaImeServer" }
    if ($wlN -gt 0) { return "WeaselServer" }
    return ""
}

function Measure-Ime([string]$name) {
    $p = Get-ImeProc $name
    if (-not $p) { return $null }
    # 预热：先把候选窗唤出来，避免进程冷启动混进第一个样本
    [ImeLat]::Key(0x4E); Start-Sleep -Milliseconds 900; [ImeLat]::Key(0x1B); Start-Sleep -Milliseconds 300

    $cpu0 = $p.TotalProcessorTime
    $lat = @()
    for ($i = 0; $i -lt $Samples; $i++) {
        $ms = [ImeLat]::Measure([uint32]$p.Id, 0x4E, $TimeoutMs)
        if ($ms -ge 0) { $lat += $ms }
        Start-Sleep -Milliseconds 120
    }
    [ImeLat]::Key(0x1B)
    $cpu1 = $p.TotalProcessorTime
    if ($lat.Count -eq 0) { return $null }

    $s = $lat | Sort-Object
    $n = $s.Count
    $median = if ($n % 2 -eq 1) { $s[[int]($n / 2)] } else { ($s[$n / 2 - 1] + $s[$n / 2]) / 2 }
    [pscustomobject]@{
        输入法   = $name
        样本      = $n
        中位ms   = [math]::Round($median, 2)
        P95ms    = [math]::Round($s[[Math]::Min($n - 1, [int]($n * 0.95))], 2)
        最小ms   = [math]::Round($s[0], 2)
        最大ms   = [math]::Round($s[$n - 1], 2)
        CPU每键ms = [math]::Round((($cpu1 - $cpu0).TotalMilliseconds / $n), 2)
        工作集MB = [math]::Round($p.WorkingSet64 / 1MB, 1)
    }
}

$ws = New-Object -ComObject WScript.Shell
$ws.AppActivate("记事本") | Out-Null
Start-Sleep -Milliseconds 700
Write-Host "前台窗口: $( [ImeLat]::Title() )`n"

$results = @()
$active = Detect-Active
Write-Host "当前激活: $(if($active){$active}else{'未知（可能是微软拼音）'})"

if ($active) {
    $r = Measure-Ime $active
    if ($r) { $results += $r }
}

if (-not $NoSwitch) {
    for ($trip = 0; $trip -lt 4; $trip++) {
        $other = if ($active -eq "MetasequoiaImeServer") { "WeaselServer" } elseif ($active -eq "WeaselServer") { "MetasequoiaImeServer" } else { "MetasequoiaImeServer" }
        if (($results | Where-Object { $_.输入法 -eq $other })) { break }
        [ImeLat]::Combo(0x5B, 0x20)      # Win + Space
        Start-Sleep -Milliseconds 1100
        $now = Detect-Active
        Write-Host "切换后: $(if($now){$now}else{'未知（跳过）'})"
        if ($now -and -not ($results | Where-Object { $_.输入法 -eq $now })) {
            $r = Measure-Ime $now
            if ($r) { $results += $r; $active = $now }
        }
    }
}

$results | Format-Table -AutoSize
