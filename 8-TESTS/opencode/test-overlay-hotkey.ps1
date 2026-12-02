Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D16 {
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
  if (-not $p) { Write-Output "NO HOST"; return -1 }
  $h = $p.MainWindowHandle
  [D16]::ShowWindow($h, 9) | Out-Null
  if ([D16]::GetForegroundWindow() -ne $h) {
    [D16]::keybd_event(0x12,0,0,[UIntPtr]::Zero); [D16]::keybd_event(0x12,0,2,[UIntPtr]::Zero)
    Start-Sleep -Milliseconds 150
    [D16]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 500
  }
  $r = New-Object D16+RECT; [D16]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { Write-Output "${n}: rect invalido"; return -1 }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $bmp.Save("C:\Users\MERSEUS\AppData\Local\Temp\opencode\$n.png", [System.Drawing.Imaging.ImageFormat]::Png)
  # cuentas verdes del panel (overlay visible) en la banda derecha
  $verdes = 0
  for ($y = 45; $y -lt $ht - 10; $y += 5) { for ($x = [int]($w*0.62); $x -lt $w - 8; $x += 4) {
    $c = $bmp.GetPixel($x, $y); if ($c.G -gt 90 -and $c.G -gt ($c.R + 35) -and $c.G -gt ($c.B + 35)) { $verdes++ } } }
  # brillo del area de juego
  $sum = 0.0; $cnt = 0
  for ($y = 45; $y -lt $ht - 5; $y += 7) { for ($x = 5; $x -lt [int]($w*0.7); $x += 7) {
    $c = $bmp.GetPixel($x, $y); $sum += ($c.R + $c.G + $c.B) / 3.0; $cnt++ } }
  $g.Dispose(); $bmp.Dispose()
  Write-Output (": {0}x{1} brilloJuego={2:N1} verdesPanel={3}" -f $w, $ht, ($sum/$cnt), $verdes)
  return $verdes
}
function Hot([int]$id) {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D16]::PostMessageW($p.MainWindowHandle, 0x0312, [IntPtr]$id, [IntPtr]::Zero) | Out-Null
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
$log = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
$mark = (Get-Content $log | Measure-Object -Line).Lines
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
Write-Output "=== 1) ventana inicial (overlay debe estar visible) ==="
Shot "ov-win1" | Out-Null
Write-Output "=== 2) Ctrl+F1 en ventana (DESHABILITADO: sigue visible) ==="
Hot 0x4756
Start-Sleep -Seconds 2
Shot "ov-win2" | Out-Null
Write-Output "=== 3) Ctrl+F1 otra vez en ventana (sigue visible) ==="
Hot 0x4756
Start-Sleep -Seconds 2
Shot "ov-win3" | Out-Null
Write-Output "=== 4) entrar pantalla completa ==="
Hot 0x4757
Start-Sleep -Seconds 4
Shot "ov-full1" | Out-Null
Write-Output "=== 5) Ctrl+F1 en fullscreen (HABILITADO: debe ocultar) ==="
Hot 0x4756
Start-Sleep -Seconds 2
Shot "ov-full2" | Out-Null
Write-Output "=== 6) Ctrl+F1 otra vez en fullscreen (debe mostrar) ==="
Hot 0x4756
Start-Sleep -Seconds 2
Shot "ov-full3" | Out-Null
Write-Output "=== 7) volver a ventana (overlay debe estar visible) ==="
Hot 0x4757
Start-Sleep -Seconds 5
Shot "ov-win4" | Out-Null
Write-Output "=== LOG ==="
Get-Content $log | Select-Object -Skip $mark | Select-String -Pattern 'Ctrl\+F1|Overlay|preparado|Textura compartida' | Out-String
