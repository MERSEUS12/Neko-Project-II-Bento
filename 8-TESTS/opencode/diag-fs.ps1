Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public class D1 {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public static List<IntPtr> Kids(IntPtr r) { var l = new List<IntPtr>(); EnumChildWindows(r, (h, x) => { l.Add(h); return true; }, IntPtr.Zero); return l; }
  public static string Cls(IntPtr h) { var sb = new StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString(); }
}
"@
function Shot([string]$n) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select -First 1
  if (-not $p) { Write-Output "NO HOST ($n)"; return }
  $h = $p.MainWindowHandle
  $r = New-Object D1+RECT; [D1]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  if ($w -le 0 -or $ht -le 0) { Write-Output "${n}: rect invalido"; return }
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $out = "C:\Users\MERSEUS\AppData\Local\Temp\opencode\$n.png"
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
  # brillo medio del area de cliente
  $b2 = [System.Drawing.Bitmap]::FromFile($out)
  $sum = 0.0; $cnt = 0
  for ($y = 35; $y -lt $b2.Height - 5; $y += 7) { for ($x = 5; $x -lt $b2.Width - 5; $x += 7) {
    $c = $b2.GetPixel($x, $y); $sum += ($c.R + $c.G + $c.B) / 3.0; $cnt++ } }
  $b2.Dispose()
  Write-Output ("${n}: {0}x{1}  brilloMedio={2:N1}" -f $w, $ht, ($sum / $cnt))
}
function F11 {
  [D1]::keybd_event(0x11,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D1]::keybd_event(0x7A,0,0,[IntPtr]::Zero); Start-Sleep -m 60
  [D1]::keybd_event(0x7A,0,2,[IntPtr]::Zero); Start-Sleep -m 60
  [D1]::keybd_event(0x11,0,2,[IntPtr]::Zero)
}
$ErrorActionPreference = "SilentlyContinue"
Get-Process GamingOverlayHost,NP21kai_windows | Stop-Process -Force
Start-Sleep -Seconds 3
Start-Process 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\GamingOverlayHost\build-local\bin\Release\GamingOverlayHost.exe' -ArgumentList '--emulator "E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe"'
Start-Sleep -Seconds 10
Write-Output "=== 1) WINDOWED inicial ==="
Shot "d1-windowed"
Write-Output "=== 2) Ctrl+F11 -> fullscreen ==="
F11; Start-Sleep -Seconds 3; Shot "d1-fullscreen"
Write-Output "=== 3) Ctrl+F11 -> windowed otra vez ==="
F11; Start-Sleep -Seconds 3; Shot "d1-windowed2"

Write-Output "=== VENTANAS tras salir ==="
$hp = Get-Process GamingOverlayHost | Where-Object { $_.MainWindowTitle } | Select -First 1
$h = $hp.MainWindowHandle
$wr = New-Object D1+RECT; [D1]::GetWindowRect($h, [ref]$wr) | Out-Null
$cr = New-Object D1+RECT; [D1]::GetClientRect($h, [ref]$cr) | Out-Null
Write-Output ("host win={0}x{1} client={2}x{3}" -f ($wr.Right-$wr.Left),($wr.Bottom-$wr.Top),($cr.Right-$cr.Left),($cr.Bottom-$cr.Top))
foreach ($k in [D1]::Kids($h)) {
  $kr = New-Object D1+RECT; [D1]::GetWindowRect($k, [ref]$kr) | Out-Null
  $kc = New-Object D1+RECT; [D1]::GetClientRect($k, [ref]$kc) | Out-Null
  Write-Output ("  '{0}' win={1}x{2} cli={3}x{4} vis={5}" -f [D1]::Cls($k),($kr.Right-$kr.Left),($kr.Bottom-$kr.Top),($kc.Right-$kc.Left),($kc.Bottom-$kc.Top),[D1]::IsWindowVisible($k))
}
Write-Output "=== LOG ==="
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 22 | Out-String
