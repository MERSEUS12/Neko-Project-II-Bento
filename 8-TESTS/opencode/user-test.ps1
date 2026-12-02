Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D5 {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Shot([string]$n) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
  if (-not $p) { Write-Output "NO HOST (${n})"; return }
  $h = $p.MainWindowHandle
  [D5]::ShowWindow($h, 9) | Out-Null
  [D5]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 700
  $r = New-Object D5+RECT; [D5]::GetWindowRect($h, [ref]$r) | Out-Null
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
  Write-Output ("${n}: {0}x{1} brilloZonaJuego={2:N1}" -f $w, $ht, ($sum / $cnt))
}
function F11 {
  [D5]::keybd_event(0x11,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D5]::keybd_event(0x7A,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D5]::keybd_event(0x7A,0,2,[IntPtr]::Zero); Start-Sleep -m 60
  [D5]::keybd_event(0x11,0,2,[IntPtr]::Zero)
}
$ErrorActionPreference = "SilentlyContinue"
Write-Output "=== estado ACTUAL (fullscreen del usuario) ==="
Shot "u1-fullscreen"
Write-Output "=== Ctrl+F11 -> modo ventana ==="
F11; Start-Sleep -Seconds 4
Shot "u2-windowed"
Write-Output "=== log ==="
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 8 | Out-String
