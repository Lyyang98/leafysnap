# 水杉输入法手误容错实测
# ======================
# 关键点：每一轮都先打一个"肯定能出中文"的串做自检，自检不通过就换输入法/切中英模式，
#         避免把"没激活输入法"误判成"输入法不行"。

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices; using System.Text;
public static class KX {
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  public static void Key(byte vk){ keybd_event(vk,0,0,UIntPtr.Zero); keybd_event(vk,0,2,UIntPtr.Zero); }
  public static void Combo(byte mods, byte key){ keybd_event(mods,0,0,UIntPtr.Zero); keybd_event(key,0,0,UIntPtr.Zero); keybd_event(key,0,2,UIntPtr.Zero); keybd_event(mods,0,2,UIntPtr.Zero); }
  public static string Title(IntPtr h){ var sb = new StringBuilder(512); GetWindowText(h, sb, 512); return sb.ToString(); }
}
"@

$ErrorActionPreference = "Continue"
$np = Get-Process notepad -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $np) { Start-Process notepad | Out-Null; Start-Sleep -Seconds 2; $np = Get-Process notepad | Select-Object -First 2 | Select-Object -Last 1 }
[KX]::SetForegroundWindow($np.MainWindowHandle) | Out-Null
Start-Sleep -Milliseconds 600
Write-Host "前台: $([KX]::Title([KX]::GetForegroundWindow()))"
$savedClip = ""; try { $savedClip = Get-Clipboard -Raw -ErrorAction SilentlyContinue } catch {}

function AskText([string]$seq) {
  [KX]::Combo(0x11,0x41); Start-Sleep -Milliseconds 90
  [KX]::Key(0x2E); Start-Sleep -Milliseconds 130
  foreach ($c in $seq.ToCharArray()) { [KX]::Key([byte][char]([char]::ToUpper($c))); Start-Sleep -Milliseconds 65 }
  Start-Sleep -Milliseconds 250
  [KX]::Key(0x20); Start-Sleep -Milliseconds 450      # 空格上屏首选
  [KX]::Key(0x1B); Start-Sleep -Milliseconds 150
  [KX]::Combo(0x11,0x41); Start-Sleep -Milliseconds 110
  [KX]::Combo(0x11,0x43); Start-Sleep -Milliseconds 280
  $o = Get-Clipboard -Raw -ErrorAction SilentlyContinue
  return ([string]$o).Trim()
}

function HasCJK([string]$s) { return ($s -match '[\u4e00-\u9fff]') }

# ---------- 自检：确保当前是"中文输入状态" ----------
$ok = $false
for ($i = 0; $i -lt 6; $i++) {
  $t = AskText "nihao"
  Write-Host "自检[$i] nihao → 「$t」"
  if (HasCJK $t) { $ok = $true; break }
  # 可能只是英文模式：先试 Shift 切换，再试 Win+Space 换输入法
  if ($i % 2 -eq 0) { [KX]::Key(0x10); Start-Sleep -Milliseconds 500 }
  else { [KX]::Combo(0x5B, 0x20); Start-Sleep -Milliseconds 1100 }
}
if (-not $ok) { Write-Host "自检始终不通过，放弃测量"; try { Set-Clipboard -Value $savedClip } catch {}; exit 1 }

# ---------- 正式用例 ----------
$cases = @(
  @{ keys = "zheshixindeyitian";  desc = "正确写法：这是新的一天" },
  @{ keys = "zheshixnideyitian";  desc = "xin 打反成 xni" },
  @{ keys = "shagnban";           desc = "shang 打反成 shagn（上班）" },
  @{ keys = "jintiann";           desc = "多打一个 n（今天）" },
  @{ keys = "hintian";            desc = "按错相邻键 h→j（今天）" },
  @{ keys = "zhidaoo";            desc = "末尾多打 o（知道）" }
)
$results = @()
foreach ($c in $cases) {
  $out = AskText $c.keys
  $results += [pscustomobject]@{ 输入 = $c.keys; 说明 = $c.desc; 上屏 = $out }
  Start-Sleep -Milliseconds 200
}
try { Set-Clipboard -Value $savedClip } catch {}
$results | Format-Table -AutoSize -Wrap
