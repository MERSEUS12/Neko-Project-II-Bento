Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D3 {
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
$script:h = [IntPtr]::Zero
function Shot([string]$n) {
  $r = New-Object D3+RECT; [D3]::GetWindowRect($script:h, [ref]$r) | Out-Null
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
  [D3]::keybd_event(0x11,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D3]::keybd_event(0x7A,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D3]::keybd_event(0x7A,0,2,[IntPtr]::Zero); Start-Sleep -m 60
  [D3]::keybd_event(0x11,0,2,[IntPtr]::Zero)
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
$log = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
$p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
$script:h = $p.MainWindowHandle
[D3]::ShowWindow($script:h, 9) | Out-Null
[D3]::SetForegroundWindow($script:h) | Out-Null
$mark = (Get-Content $log | Measure-Object -Line).Lines
Write-Output "=== 1) windowed inicial ==="
Shot "m1-windowed"
Write-Output "=== 2) Ctrl+F11 -> fullscreen (hotkey) ==="
F11; Start-Sleep -Seconds 3; Shot "m1-fullscreen"
Write-Output "=== 3) WM_COMMAND 0x5102 -> windowed (ORDEN DEL MENU) ==="
[D3]::PostMessageW($script:h, 0x0111, [IntPtr]0x5102, [IntPtr]::Zero) | Out-Null
Start-Sleep -Seconds 4; Shot "m1-windowed2"
Write-Output "=== LOG ==="
Get-Content $log | Select-Object -Skip $mark | Out-String
