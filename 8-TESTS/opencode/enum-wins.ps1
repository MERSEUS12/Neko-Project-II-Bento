Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public class E9 {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public static List<IntPtr> Kids(IntPtr root) {
    var list = new List<IntPtr>();
    EnumChildWindows(root, (h, l) => { list.Add(h); return true; }, IntPtr.Zero);
    return list;
  }
  public static string Cls(IntPtr h) { var sb = new StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString(); }
  public static string Txt(IntPtr h) { var sb = new StringBuilder(256); GetWindowText(h, sb, 256); return sb.ToString(); }
}
"@

$hp = Get-Process GamingOverlayHost -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
if (-not $hp) { Write-Output "NO HOST"; exit 1 }
$h = $hp.MainWindowHandle
Write-Output "HOST pid=$($hp.Id) hwnd=$h clase=$([E9]::Cls($h)) titulo='$([E9]::Txt($h))'"
$r = New-Object E9+RECT; [E9]::GetWindowRect($h, [ref]$r) | Out-Null
Write-Output "  window rect: $($r.Left),$($r.Top) $($r.Right - $r.Left)x$($r.Bottom - $r.Top)"
$c = New-Object E9+RECT; [E9]::GetClientRect($h, [ref]$c) | Out-Null
Write-Output "  client rect: $($c.Right - $c.Left)x$($c.Bottom - $c.Top)"

foreach ($k in [E9]::Kids($h)) {
  $kr = New-Object E9+RECT; [E9]::GetWindowRect($k, [ref]$kr) | Out-Null
  $kc = New-Object E9+RECT; [E9]::GetClientRect($k, [ref]$kc) | Out-Null
  $par = [E9]::GetParent($k)
  $vis = [E9]::IsWindowVisible($k)
  Write-Output ("  hijo hwnd=$k clase='{0}' titulo='{1}' win={2}x{3} cli={4}x{5} visible={6} parent={7}" -f `
    [E9]::Cls($k), [E9]::Txt($k), ($kr.Right-$kr.Left), ($kr.Bottom-$kr.Top), `
    ($kc.Right-$kc.Left), ($kc.Bottom-$kc.Top), $vis, $par)
}

Write-Output "--- NP2kai ---"
$np = Get-Process NP21kai_windows -ErrorAction SilentlyContinue
if ($np) {
  Write-Output "  pid=$($np.Id) mainHwnd=$($np.MainWindowHandle)"
  foreach ($k in [E9]::Kids($np.MainWindowHandle)) {
    $kr = New-Object E9+RECT; [E9]::GetWindowRect($k, [ref]$kr) | Out-Null
    Write-Output ("    kid '{0}' {1}x{2} visible={3}" -f [E9]::Cls($k), ($kr.Right-$kr.Left), ($kr.Bottom-$kr.Top), [E9]::IsWindowVisible($k))
  }
} else { Write-Output "  NO CORRE" }
