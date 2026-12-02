Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class D9 {
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Brillo {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $p) { return -1 }
  $h = $p.MainWindowHandle
  [D9]::ShowWindow($h, 9) | Out-Null
  [D9]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 600
  $r = New-Object D9+RECT; [D9]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { return -1 }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $sum = 0.0; $cnt = 0
  for ($y = 45; $y -lt $bmp.Height - 5; $y += 7) { for ($x = 5; $x -lt [int]($bmp.Width*0.7); $x += 7) {
    $c = $bmp.GetPixel($x, $y); $sum += ($c.R + $c.G + $c.B) / 3.0; $cnt++ } }
  $g.Dispose(); $bmp.Dispose()
  return [math]::Round($sum / $cnt, 1)
}
function HotFs {
  $p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  [D9]::PostMessageW($p.MainWindowHandle, 0x0312, [IntPtr]0x4757, [IntPtr]::Zero) | Out-Null
}
$ErrorActionPreference = "SilentlyContinue"
for ($i = 1; $i -le 3; $i++) {
  HotFs; Start-Sleep -Seconds 4
  $fs = Brillo
  HotFs; Start-Sleep -Seconds 4
  $wd = Brillo
  Write-Output "ciclo ${i}: fullscreen=$fs  windowed=$wd"
}
