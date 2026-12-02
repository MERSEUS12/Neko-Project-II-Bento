Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D6 {
  [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
const uint EXT = 0x0001; const uint KEYUP = 0x0002;
function F11 {
  [D6]::keybd_event(0x11, 0, 0, [IntPtr]::Zero); Start-Sleep -m 80
  [D6]::keybd_event(0x7A, 0, $EXT, [IntPtr]::Zero); Start-Sleep -m 80
  [D6]::keybd_event(0x7A, 0, ($EXT -bor $KEYUP), [IntPtr]::Zero); Start-Sleep -m 80
  [D6]::keybd_event(0x11, 0, $KEYUP, [IntPtr]::Zero)
}
function Info([string]$t) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $p) { Write-Output "${t}: NO HOST"; return }
  $r = New-Object D6+RECT; [D6]::GetWindowRect($p.MainWindowHandle, [ref]$r) | Out-Null
  Write-Output ("${t}: {0}x{1}@({2},{3}) fg={4}" -f ($r.Right-$r.Left),($r.Bottom-$r.Top),$r.Left,$r.Top,[D6]::GetForegroundWindow())
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
$log = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
$mark = (Get-Content $log | Measure-Object -Line).Lines
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
$p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
[D6]::ShowWindow($p.MainWindowHandle, 9) | Out-Null
[D6]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
Start-Sleep -Seconds 1
Info "antes"
F11; Start-Sleep -Seconds 4; Info "tras F11"
F11; Start-Sleep -Seconds 4; Info "tras F11 x2"
Write-Output "=== LOG nuevo ==="
Get-Content $log | Select-Object -Skip $mark | Out-String
