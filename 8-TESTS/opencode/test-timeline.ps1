param([string]$Build = "new")
Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class W2 {
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int max);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int idx);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  public static IntPtr FindNp2(IntPtr host) {
    IntPtr found = IntPtr.Zero;
    EnumChildWindows(host, (h, l) => {
      var sb = new StringBuilder(256); GetClassName(h, sb, 256);
      if (sb.ToString() == "NP2-MainWindow") { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public static string State(IntPtr h) {
    RECT wr, cr; GetWindowRect(h, out wr); GetClientRect(h, out cr);
    int st = GetWindowLong(h, -16);
    bool cap = (st & 0x00C00000) != 0;   // WS_CAPTION
    bool child = (st & 0x40000000) != 0; // WS_CHILD
    return string.Format("outer={0}x{1} client={2}x{3} caption={4} child={5} style=0x{6:X}",
      wr.Right - wr.Left, wr.Bottom - wr.Top,
      cr.Right - cr.Left, cr.Bottom - cr.Top, cap, child, st);
  }
}
"@
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
if ($Build -eq "old") {
  $exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe'
} else {
  $exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe'
}
$log = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
$mark = (Get-Content $log | Measure-Object -Line).Lines
Start-Process $exe -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
$hp = (Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
$np2 = [W2]::FindNp2($hp)
Write-Output "host=$hp np2=$np2"
Write-Output ("INICIAL  " + [W2]::State($np2))
# entrar fullscreen
[W2]::PostMessageW($hp, 0x0312, [IntPtr]0x4757, [IntPtr]::Zero) | Out-Null
$last = ""
$t0 = Get-Date
while (((Get-Date) - $t0).TotalMilliseconds -lt 3000) {
  $s = [W2]::State($np2)
  if ($s -ne $last) { $ms = [int]((Get-Date) - $t0).TotalMilliseconds; Write-Output ("+${ms}ms FS  " + $s); $last = $s }
  Start-Sleep -Milliseconds 100
}
Start-Sleep -Seconds 2
Write-Output "--- SALIDA ---"
$mark2 = (Get-Content $log | Measure-Object -Line).Lines
[W2]::PostMessageW($hp, 0x0312, [IntPtr]0x4757, [IntPtr]::Zero) | Out-Null
$last = ""
$t0 = Get-Date
while (((Get-Date) - $t0).TotalMilliseconds -lt 5000) {
  $s = [W2]::State($np2)
  if ($s -ne $last) { $ms = [int]((Get-Date) - $t0).TotalMilliseconds; Write-Output ("+${ms}ms OUT " + $s); $last = $s }
  Start-Sleep -Milliseconds 100
}
Write-Output "--- LOG salida ---"
Get-Content $log | Select-Object -Skip $mark2 | Select-String -Pattern 'CRT|Textura|conservada|adaptado|quad|Contenedor' | Out-String
