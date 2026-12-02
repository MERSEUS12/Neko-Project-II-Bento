Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class O1 {
  [DllImport("user32.dll")] public static extern IntPtr FindWindowW(string c, string t);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Shot([string]$n) {
  $r = New-Object O1+RECT; [O1]::GetWindowRect($script:h, [ref]$r) | Out-Null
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
Start-Sleep -Seconds 10
$script:h = [O1]::FindWindowW("GamingOverlayHostWindow", "Gaming Overlay Container")
if ($script:h -eq [IntPtr]::Zero) { Write-Output "NO ENCONTRADO (binario viejo)"; exit 1 }
Write-Output "hwnd viejo=$($script:h)"
[O1]::ShowWindow($script:h, 9) | Out-Null
[O1]::SetForegroundWindow($script:h) | Out-Null
Start-Sleep -Seconds 2
Write-Output "=== 1) WINDOWED (viejo) ==="
Shot "o1-windowed"
Write-Output "=== 2) WM_COMMAND 0x5103 fullscreen ==="
[O1]::PostMessageW($script:h, 0x0111, [IntPtr]0x5103, [IntPtr]::Zero) | Out-Null
Start-Sleep -Seconds 4
Shot "o1-fullscreen"
Write-Output "=== 3) WM_COMMAND 0x5102 windowed ==="
[O1]::PostMessageW($script:h, 0x0111, [IntPtr]0x5102, [IntPtr]::Zero) | Out-Null
Start-Sleep -Seconds 4
Shot "o1-windowed2"
Write-Output "=== LOG viejo ==="
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 10 | Out-String
