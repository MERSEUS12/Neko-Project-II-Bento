Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D18 {
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int idx);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Shot([string]$n) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $p) { Write-Output "NO HOST"; return }
  $h = $p.MainWindowHandle
  [D18]::ShowWindow($h, 9) | Out-Null
  if ([D18]::GetForegroundWindow() -ne $h) {
    [D18]::keybd_event(0x12,0,0,[UIntPtr]::Zero); [D18]::keybd_event(0x12,0,2,[UIntPtr]::Zero)
    Start-Sleep -Milliseconds 150
    [D18]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 500
  }
  $fg = if ([D18]::GetForegroundWindow() -eq $h) { "" } else { " [FG-FAIL]" }
  $r = New-Object D18+RECT; [D18]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { Write-Output "${n}: rect invalido"; return }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $bmp.Save("C:\Users\MERSEUS\AppData\Local\Temp\opencode\$n.png", [System.Drawing.Imaging.ImageFormat]::Png)
  $verdes = 0
  for ($y = 45; $y -lt $ht - 10; $y += 5) { for ($x = [int]($w*0.62); $x -lt $w - 8; $x += 4) {
    $c = $bmp.GetPixel($x, $y); if ($c.G -gt 90 -and $c.G -gt ($c.R + 35) -and $c.G -gt ($c.B + 35)) { $verdes++ } } }
  # titulo (fila 8) y fila bajo titulo (36 = donde estaria el menu)
  $tsum = 0; $tc = 0
  for ($x = 60; $x -lt [int]($w*0.5); $x += 7) { $c = $bmp.GetPixel($x, 8); $tsum += ($c.R+$c.G+$c.B)/3; $tc++ }
  $claro = 0; $tot = 0
  for ($x = 5; $x -lt [int]($w*0.35); $x += 3) { $c = $bmp.GetPixel($x, 36); $tot++; if (($c.R+$c.G+$c.B)/3 -gt 140) { $claro++ } }
  $g.Dispose(); $bmp.Dispose()
  $st = [D18]::GetWindowLong($h, -16)
  $menu = if ($st -band 0x8000) { "menu=SI" } else { "menu=NO" }
  Write-Output (": {0}x{1} verdesPanel={2} titulo={3:N0} clarosBajoTitulo={4}/{5} {6}{7}" -f $w, $ht, $verdes, ($tsum/$tc), $claro, $tot, $menu, $fg)
}
function Hot([int]$id) {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D18]::PostMessageW($p.MainWindowHandle, 0x0312, [IntPtr]$id, [IntPtr]::Zero) | Out-Null
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
$log = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
$mark = (Get-Content $log | Measure-Object -Line).Lines
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
Write-Output "=== 1) ventana (sin menu, sin overlay) ==="; Shot "ej-win1"
Write-Output "=== 2) Ctrl+F1 en ventana (ignorado) ==="; Hot 0x4756; Start-Sleep -Seconds 2; Shot "ej-win2"
Write-Output "=== 3) fullscreen ==="; Hot 0x4757; Start-Sleep -Seconds 4; Shot "ej-full1"
Write-Output "=== 4) Ctrl+F1 fullscreen (oculta) ==="; Hot 0x4756; Start-Sleep -Seconds 2; Shot "ej-full2"
Write-Output "=== 5) Ctrl+F1 fullscreen (muestra) ==="; Hot 0x4756; Start-Sleep -Seconds 2; Shot "ej-full3"
Write-Output "=== 6) salir a ventana ==="; Hot 0x4757; Start-Sleep -Seconds 5; Shot "ej-win3"
Write-Output "=== LOG ==="
Get-Content $log | Select-Object -Skip $mark | Select-String -Pattern 'Ctrl\+F1|Overlay |preparado|Textura compartida|Contenedor' | Out-String
