Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D2 {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Shot([string]$n) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
  if (-not $p) { Write-Output "NO HOST ($n)"; return }
  $h = $p.MainWindowHandle
  [D2]::ShowWindow($h, 9) | Out-Null
  [D2]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 600
  $r = New-Object D2+RECT; [D2]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { Write-Output "${n}: rect invalido"; return }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $out = "C:\Users\MERSEUS\AppData\Local\Temp\opencode\$n.png"
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose()
  $sum = 0.0; $cnt = 0
  for ($y = 45; $y -lt $bmp.Height - 5; $y += 7) { for ($x = 5; $x -lt $bmp.Width - 5; $x += 7) {
    $c = $bmp.GetPixel($x, $y); $sum += ($c.R + $c.G + $c.B) / 3.0; $cnt++ } }
  $bmp.Dispose()
  Write-Output ("${n}: {0}x{1} brillo={2:N1}" -f $w, $ht, ($sum / $cnt))
}
function F11 {
  [D2]::keybd_event(0x11,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D2]::keybd_event(0x7A,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D2]::keybd_event(0x7A,0,2,[IntPtr]::Zero); Start-Sleep -m 60
  [D2]::keybd_event(0x11,0,2,[IntPtr]::Zero)
}
function F1 {
  [D2]::keybd_event(0x11,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D2]::keybd_event(0x70,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D2]::keybd_event(0x70,0,2,[IntPtr]::Zero); Start-Sleep -m 60
  [D2]::keybd_event(0x11,0,2,[IntPtr]::Zero)
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
$log = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
$mark = (Get-Content $log | Measure-Object -Line).Lines
Write-Output "=== 1) WINDOWED inicial ==="
Shot "e1-windowed"
Write-Output "=== 2) Ctrl+F11 fullscreen ==="
F11; Start-Sleep -Seconds 3; Shot "e1-fullscreen"
Write-Output "=== 3) Ctrl+F11 windowed (sale negro?) ==="
F11; Start-Sleep -Seconds 3; Shot "e1-windowed2"
Write-Output "=== 4) Ctrl+F1 muestra panel sobre el negro? ==="
F1; Start-Sleep -Seconds 2; Shot "e1-panel"
Write-Output "=== 5) Ctrl+F11 fullscreen y volver otra vez ==="
F11; Start-Sleep -Seconds 3; Shot "e1-fullscreen2"
F11; Start-Sleep -Seconds 3; Shot "e1-windowed3"
Write-Output "=== LOG desde el inicio de la prueba ==="
Get-Content $log | Select-Object -Skip $mark | Out-String
