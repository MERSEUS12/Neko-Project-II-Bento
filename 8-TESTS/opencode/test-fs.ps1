Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class K8 {
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, IntPtr dwExtraInfo);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Shot([string]$name) {
  $p = Get-Process GamingOverlayHost -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
  if (-not $p) { Write-Output "NO HOST ($name)"; return }
  $h = $p.MainWindowHandle
  [K8]::ShowWindow($h, 9) | Out-Null
  [K8]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 700
  $r = New-Object K8+RECT
  [K8]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $out = "C:\Users\MERSEUS\AppData\Local\Temp\opencode\$name.png"
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Write-Output "${name}: ${w}x${ht} en ($($r.Left),$($r.Top)) -> $out"
}
function CtrlF11 {
  [K8]::keybd_event(0x11, 0, 0, [IntPtr]::Zero)        # Ctrl down
  Start-Sleep -Milliseconds 60
  [K8]::keybd_event(0x7A, 0, 0, [IntPtr]::Zero)        # F11 down
  Start-Sleep -Milliseconds 60
  [K8]::keybd_event(0x7A, 0, 2, [IntPtr]::Zero)        # F11 up
  Start-Sleep -Milliseconds 60
  [K8]::keybd_event(0x11, 0, 2, [IntPtr]::Zero)        # Ctrl up
}

$p = Get-Process GamingOverlayHost -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
if (-not $p) { Write-Output "NO HOST"; exit 1 }
$before = Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 3

Write-Output "--- estado WINDOWED (antes) ---"
Shot "host-windowed"

Write-Output "--- Ctrl+F11 -> fullscreen ---"
CtrlF11
Start-Sleep -Seconds 3
Shot "host-fullscreen"

Write-Output "--- Ctrl+F11 -> volver a ventana ---"
CtrlF11
Start-Sleep -Seconds 3
Shot "host-windowed2"

Write-Output "--- lineas nuevas del log ---"
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 8 | Out-String
