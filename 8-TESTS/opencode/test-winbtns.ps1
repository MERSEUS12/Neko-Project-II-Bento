Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class W {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
function Get-Rect([IntPtr]$h) { $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref]$r) | Out-Null; return $r }
function Click($x, $y) {
  [W]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 150
  [W]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero)
  [W]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero)
}

$proc = Get-Process electron -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -match 'NEC' } | Select-Object -First 1
if (-not $proc) { Write-Output "NO WINDOW"; exit 1 }
$h = $proc.MainWindowHandle
[W]::ShowWindow($h, 9) | Out-Null
[W]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 800
$r = Get-Rect $h
Write-Output "ventana $($r.Right - $r.Left)x$($r.Bottom - $r.Top) en ($($r.Left),$($r.Top))"

$cy = $r.Top + 20

# 1) MINIMIZAR (boton izquierdo de los tres)
Click ($r.Right - 112) $cy
Start-Sleep -Milliseconds 900
$r2 = Get-Rect $h
if ($r2.Left -le -32000) { Write-Output "MIN OK" } else { Write-Output "MIN FAIL rect=$($r2.Left),$($r2.Top)" }

# restaurar
[W]::ShowWindow($h, 9) | Out-Null
[W]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 800
$r = Get-Rect $h
Write-Output "restaurada en ($($r.Left),$($r.Top))"

# 2) MAXIMIZAR (boton central)
Click ($r.Right - 72) ($r.Top + 20)
Start-Sleep -Milliseconds 1300
$r3 = Get-Rect $h
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$w3 = $r3.Right - $r3.Left; $h3 = $r3.Bottom - $r3.Top
if ($r3.Left -le 0 -and $r3.Top -le 0 -and $w3 -ge $scr.Width -and $h3 -ge $scr.Height) {
  Write-Output "MAX OK ${w3}x${h3}"
} else {
  Write-Output "MAX FAIL rect=$($r3.Left),$($r3.Top),$w3,$h3 screen=$($scr.Width)x$($scr.Height)"
}

# 3) restaurar (mismo boton)
[W]::ShowWindow($h, 9) | Out-Null
[W]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 700
$r = Get-Rect $h
Click ($r.Right - 72) ($r.Top + 20)
Start-Sleep -Milliseconds 1100
$r4 = Get-Rect $h
Write-Output "tras 2o click: $($r4.Right - $r4.Left)x$($r4.Bottom - $r4.Top) en ($($r4.Left),$($r4.Top))"
