Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D15 {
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
  [D15]::ShowWindow($h, 9) | Out-Null
  if ([D15]::GetForegroundWindow() -ne $h) {
    [D15]::keybd_event(0x12,0,0,[UIntPtr]::Zero); [D15]::keybd_event(0x12,0,2,[UIntPtr]::Zero)
    Start-Sleep -Milliseconds 150
    [D15]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 500
  }
  $fg = if ([D15]::GetForegroundWindow() -eq $h) { "" } else { " [FG-FAIL]" }
  $r = New-Object D15+RECT; [D15]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { Write-Output "${n}: rect invalido"; return }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $bmp.Save("C:\Users\MERSEUS\AppData\Local\Temp\opencode\$n.png", [System.Drawing.Imaging.ImageFormat]::Png)
  $sum = 0.0; $cnt = 0
  for ($y = 45; $y -lt $bmp.Height - 5; $y += 7) { for ($x = 5; $x -lt [int]($bmp.Width*0.7); $x += 7) {
    $c = $bmp.GetPixel($x, $y); $sum += ($c.R + $c.G + $c.B) / 3.0; $cnt++ } }
  # barra de titulo: media de la fila y=8
  $tsum = 0.0
  for ($x = 60; $x -lt [int]($w*0.5); $x += 7) { $c = $bmp.GetPixel($x, 8); $tsum += ($c.R + $c.G + $c.B) / 3.0 }
  $tcount = [int](([int]($w*0.5) - 60) / 7)
  $g.Dispose(); $bmp.Dispose()
  $st = [D15]::GetWindowLong($h, -16)
  $menu = if ($st -band 0x8000) { "menu=SI" } else { "menu=NO" }
  Write-Output (": {0}x{1} brilloJuego={2:N1} tituloBrillo={3:N0} {4}{5}" -f $w, $ht, ($sum / $cnt), ($tsum / $tcount), $menu, $fg)
}
function HotFs {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D15]::PostMessageW($p.MainWindowHandle, 0x0312, [IntPtr]0x4757, [IntPtr]::Zero) | Out-Null
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
$log = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
$mark = (Get-Content $log | Measure-Object -Line).Lines
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
Write-Output "=== 1) ventana (sin menu, titulo oscuro, panel visible) ==="
Shot "dep-window"
HotFs
Start-Sleep -Seconds 4
Write-Output "=== 2) pantalla completa ==="
Shot "dep-full"
HotFs
Start-Sleep -Seconds 5
Write-Output "=== 3) de vuelta a ventana ==="
Shot "dep-window2"
Write-Output "=== LOG ==="
Get-Content $log | Select-Object -Skip $mark | Select-String -Pattern 'preparado|Textura compartida|Contenedor|conservada|quad' | Out-String
