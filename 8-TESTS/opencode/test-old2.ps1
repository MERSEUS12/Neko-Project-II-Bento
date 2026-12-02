Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class O2 {
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Shot([string]$n, [IntPtr]$h) {
  $r = New-Object O2+RECT; [O2]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { Write-Output "${n}: rect invalido"; return }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $out = "C:\Users\MERSEUS\AppData\Local\Temp\opencode\$n.png"
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose()
  $sum = 0.0; $cnt = 0
  for ($y = 35; $y -lt $bmp.Height - 5; $y += 7) { for ($x = 5; $x -lt $bmp.Width - 5; $x += 7) {
    $c = $bmp.GetPixel($x, $y); $sum += ($c.R + $c.G + $c.B) / 3.0; $cnt++ } }
  $bmp.Dispose()
  Write-Output ("${n}: {0}x{1} brillo={2:N1}" -f $w, $ht, ($sum / $cnt))
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe'
Start-Sleep -Seconds 12
$p = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output "SIN VENTANA (viejo)"; Get-Process GamingOverlayHost | ForEach-Object { "  pid $($_.Id) hwnd=$($_.MainWindowHandle)" }; exit 1 }
$h = $p.MainWindowHandle
$sb = New-Object System.Text.StringBuilder(256); [O2]::GetClassName($h, $sb, 256) | Out-Null
$t2 = New-Object System.Text.StringBuilder(256); [O2]::GetWindowText($h, $t2, 256) | Out-Null
Write-Output "VIEJO pid=$($p.Id) hwnd=$h clase=$($sb.ToString()) titulo='$($t2.ToString())'"
[O2]::ShowWindow($h, 9) | Out-Null
[O2]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Seconds 2
Write-Output "=== 1) WINDOWED (viejo) ==="
Shot "o1-windowed" $h
Write-Output "=== 2) 0x5103 fullscreen ==="
[O2]::PostMessageW($h, 0x0111, [IntPtr]0x5103, [IntPtr]::Zero) | Out-Null
Start-Sleep -Seconds 4
Shot "o1-fullscreen" $h
Write-Output "=== 3) 0x5102 windowed ==="
[O2]::PostMessageW($h, 0x0111, [IntPtr]0x5102, [IntPtr]::Zero) | Out-Null
Start-Sleep -Seconds 4
Shot "o1-windowed2" $h
Write-Output "=== LOG ==="
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 8 | Out-String
