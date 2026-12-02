param([string]$Build = "new")
. 'C:\Users\MERSEUS\AppData\Local\Temp\opencode\dump-wins.ps1'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D11 {
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
}
"@
function HotFs {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D11]::PostMessageW($p.MainWindowHandle, 0x0312, [IntPtr]0x4757, [IntPtr]::Zero) | Out-Null
}
function Cmd([uint32]$id) {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D11]::PostMessageW($p.MainWindowHandle, 0x0111, [IntPtr]$id, [IntPtr]::Zero) | Out-Null
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
if ($Build -eq "old") {
  $exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe'
} else {
  $exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe'
}
Start-Process $exe -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
Dump "${Build}/windowed inicial"
if ($Build -eq "old") { Cmd 0x5103 } else { HotFs }
Start-Sleep -Seconds 5
Dump "${Build}/fullscreen +5s"
if ($Build -eq "old") { Cmd 0x5102 } else { HotFs }
Start-Sleep -Milliseconds 500
Dump "${Build}/salida +0.5s"
Start-Sleep -Seconds 2
Dump "${Build}/salida +2.5s"
Start-Sleep -Seconds 4
Dump "${Build}/salida +6.5s"
