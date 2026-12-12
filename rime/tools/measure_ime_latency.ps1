# IME 端到端延时测量
# ==================
# 方法：向记事本逐键发送字符，用 Stopwatch 轮询「输入法进程的可见候选窗是否出现」，
#       从按键到候选窗可见的时间 = 端到端延时。两边用同一套方法，可比。
#
# 用法：
#   powershell -File tools/measure_ime_latency.ps1 -ImeName MetasequoiaImeServer
#   powershell -File tools/measure_ime_latency.ps1 -ImeName WeaselServer

param(
    [string]$ImeName = "MetasequoiaImeServer",
    [int]$Samples = 20,
    [int]$TimeoutMs = 3000
)

Add-Type -AssemblyName System.Windows.Forms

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
    [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);

    const uint GW_OWNER = 4;

    // 输入法进程的可见候选窗签名（句柄集合）
    public static string Sig(uint pid) {
        var sb = new StringBuilder();
        EnumWindows((h, l) => {
            uint wpid;
            GetWindowThreadProcessId(h, out wpid);
            if (wpid == pid && IsWindowVisible(h) && GetWindow(h, GW_OWNER) == IntPtr.Zero) {
                sb.Append(h.ToInt64().ToString("x")).Append(',');
            }
            return true;
        }, IntPtr.Zero);
        return sb.ToString();
    }

    public static void Key(byte vk) {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        keybd_event(vk, 0, 2, UIntPtr.Zero);
    }

    // 按一个键，测到候选窗签名变化为止
    public static double Measure(uint pid, byte vk, int timeoutMs) {
        Key(0x1B);                 // 先 Esc 清掉上一次的组字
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

    public static string ForegroundTitle() {
        var sb = new StringBuilder(512);
        GetWindowText(GetForegroundWindow(), sb, sb.Capacity);
        return sb.ToString();
    }
}
"@
}

$proc = Get-Process -Name $ImeName -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { throw "找不到进程 $ImeName（先切换到该输入法并打几个字把它唤醒）" }

Write-Host "目标输入法进程: $($proc.Name) (PID $($proc.Id))"
Write-Host "前台窗口: $( [ImeLat]::ForegroundTitle() )"

$cpu0 = $proc.TotalProcessorTime
$lat = @()
for ($i = 0; $i -lt $Samples; $i++) {
    $ms = [ImeLat]::Measure([uint32]$proc.Id, 0x4E, $TimeoutMs)   # 'N'
    if ($ms -ge 0) { $lat += $ms }
    Start-Sleep -Milliseconds 150
}
$cpu1 = $proc.TotalProcessorTime

# 收尾：Esc，避免留下未上屏的组字
[ImeLat]::Key(0x1B)

if ($lat.Count -eq 0) {
    Write-Host "没有捕捉到候选窗变化（可能当前不是这个输入法）"
    exit 1
}

$sorted = $lat | Sort-Object
$n = $sorted.Count
$median = if ($n % 2 -eq 1) { $sorted[[int]($n / 2)] } else { ($sorted[$n / 2 - 1] + $sorted[$n / 2]) / 2 }
$p95 = $sorted[[Math]::Min($n - 1, [int]($n * 0.95))]
$cpuPerKey = ($cpu1 - $cpu0).TotalMilliseconds / $n

Write-Host ""
Write-Host ("样本 {0} 个  中位 {1:N1} ms  P95 {2:N1} ms  最小 {3:N1}  最大 {4:N1}" -f $n, $median, $p95, $sorted[0], $sorted[$n-1])
Write-Host ("进程 CPU / 键: {0:N2} ms   当前工作集 {1:N1} MB" -f $cpuPerKey, ($proc.WorkingSet64 / 1MB))
