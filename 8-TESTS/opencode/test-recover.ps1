param([string]$Build = "new")
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D13 {
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Shot([string]$n) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $p) { Write-Output "NO HOST (${n})"; return }
  $h = $p.MainWindowHandle
  [D13]::ShowWindow($h, 9) | Out-Null
  if ([D13]::GetForegroundWindow() -ne $h) {
    [D13]::keybd_event(0x12,0,0,[UIntPtr]::Zero); [D13]::keybd_event(0x12,0,2,[UIntPtr]::Zero)
    Start-Sleep -Milliseconds 150
    [D13]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 500
  }
  $fg = if ([D13]::GetForegroundWindow() -eq $h) { "" } else { " [FG-FAIL]" }
  $r = New-Object D13+RECT; [D13]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { Write-Output "${n}: rect invalido"; return }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $out = "C:\Users\MERSEUS\AppData\Local\Temp\opencode\$n.png"
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose()
  $sum = 0.0; $cnt = 0
  for ($y = 45; $y -lt $bmp.Height - 5; $y += 7) { for ($x = 5; $x -lt [int]($bmp.Width*0.7); $x += 7) {
    $c = $bmp.GetPixel($x, $y); $sum += ($c.R + $c.G + $c.B) / 3.0; $cnt++ } }
  $bmp.Dispose()
  Write-Output (": {0}x{1} brilloJuego={2:N1}{3}" -f $w, $ht, ($sum / $cnt), $fg)
}
function HotFs {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D13]::PostMessageW($p.MainWindowHandle, 0x0312, [IntPtr]0x4757, [IntPtr]::Zero) | Out-Null
}
function Cmd([uint32]$id) {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D13]::PostMessageW($p.MainWindowHandle, 0x0111, [IntPtr]$id, [IntPtr]::Zero) | Out-Null
}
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
Write-Output "=== windowed inicial ==="
Shot "${Build}-r-window"
if ($Build -eq "old") { Cmd 0x5103 } else { HotFs }
Start-Sleep -Seconds 5
Write-Output "=== fullscreen ==="
Shot "${Build}-r-full"
if ($Build -eq "old") { Cmd 0x5102 } else { HotFs }
$el = 0
foreach ($t in 1,3,6,12,20) {
  Start-Sleep -Seconds ($t - $el); $el = $t
  Write-Output "=== salida +${t}s ==="
  Shot "${Build}-r-exit$t"
}
Write-Output "=== LOG (tras salida) ==="
Get-Content $log | Select-Object -Skip $mark | Select-String -Pattern 'CRT diagnostico|Contenedor|adaptado|conservada|quad|Textura' | Select-Object -Last 25 | Out-String
