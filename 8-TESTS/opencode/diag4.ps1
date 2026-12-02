Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public class D4 {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public static List<IntPtr> Kids(IntPtr r) { var l = new List<IntPtr>(); EnumChildWindows(r, (h, x) => { l.Add(h); return true; }, IntPtr.Zero); return l; }
  public static string Cls(IntPtr h) { var sb = new StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString(); }
}
"@
function Dump([string]$tag) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
  if (-not $p) { Write-Output "NO HOST ($tag)"; return }
  $h = $p.MainWindowHandle
  $wr = New-Object D4+RECT; [D4]::GetWindowRect($h, [ref]$wr) | Out-Null
  $cr = New-Object D4+RECT; [D4]::GetClientRect($h, [ref]$cr) | Out-Null
  Write-Output ("${tag}: host win={0}x{1}@({2},{3}) client={4}x{5}" -f ($wr.Right-$wr.Left),($wr.Bottom-$wr.Top),$wr.Left,$wr.Top,($cr.Right-$cr.Left),($cr.Bottom-$cr.Top))
  foreach ($k in [D4]::Kids($h)) {
    $kr = New-Object D4+RECT; [D4]::GetWindowRect($k, [ref]$kr) | Out-Null
    $kc = New-Object D4+RECT; [D4]::GetClientRect($k, [ref]$kc) | Out-Null
    $cls = [D4]::Cls($k)
    if ($cls -eq 'GamingOverlayHostViewport' -or $cls -eq 'NP2-MainWindow' -or $cls -like 'Chrome_WidgetWin_1*') {
      Write-Output ("   '{0}' win={1}x{2}@({3},{4}) client={5}x{6} vis={7}" -f $cls,($kr.Right-$kr.Left),($kr.Bottom-$kr.Top),$kr.Left,$kr.Top,($kc.Right-$kc.Left),($kc.Bottom-$kc.Top),[D4]::IsWindowVisible($k))
    }
  }
}
function F11 {
  [D4]::keybd_event(0x11,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D4]::keybd_event(0x7A,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D4]::keybd_event(0x7A,0,2,[IntPtr]::Zero); Start-Sleep -m 60
  [D4]::keybd_event(0x11,0,2,[IntPtr]::Zero)
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
$p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
[D4]::ShowWindow($p.MainWindowHandle, 9) | Out-Null
[D4]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
Start-Sleep -Milliseconds 800
Write-Output "=== WINDOWED ==="
Dump "win"
F11; Start-Sleep -Seconds 4
Write-Output "=== FULLSCREEN ==="
Dump "fs"
F11; Start-Sleep -Seconds 4
Write-Output "=== WINDOWED tras salir ==="
Dump "win2"
Write-Output "=== LOG ==="
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 14 | Out-String
