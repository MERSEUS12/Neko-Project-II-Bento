param(
  [string]$Shot = 'C:\Users\MERSEUS\AppData\Local\Temp\opencode\shot-now.png',
  [int]$Wait = 8
)
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class W3 {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
}
'@
$p = Get-Process NP21kai_windows -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { 'sin emulador'; exit 1 }
Start-Sleep -Seconds $Wait
$p.Refresh()
"titulo: $($p.MainWindowTitle)  hung=$([W3]::IsHungAppWindow($p.MainWindowHandle))"
$h = $p.MainWindowHandle
[W3]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 700
$r = New-Object W3+RECT
[W3]::GetWindowRect($h, [ref]$r) | Out-Null
$bmp = New-Object System.Drawing.Bitmap ($r.R-$r.L), ($r.B-$r.T)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
$bmp.Save($Shot, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"captura=$Shot"
