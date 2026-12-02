param(
  [string]$Dir   = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local',
  [string]$Image = 'C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\juegos\Seishoujo Sentai-Lakers 3.HDI',
  [string]$Shot  = 'C:\Users\MERSEUS\AppData\Local\Temp\opencode\cold2.png',
  [int]$Wait     = 9
)

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class W2 {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
}
'@

$p = Start-Process -FilePath (Join-Path $Dir 'NP21kai_windows.exe') -ArgumentList "`"$Image`"" -WorkingDirectory $Dir -PassThru
"pid=$($p.Id)"
Start-Sleep -Seconds $Wait
$p.Refresh()
"titulo: $($p.MainWindowTitle)"
$h = $p.MainWindowHandle
[W2]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 700
$r = New-Object W2+RECT
[W2]::GetWindowRect($h, [ref]$r) | Out-Null
$bmp = New-Object System.Drawing.Bitmap ($r.R-$r.L), ($r.B-$r.T)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
$bmp.Save($Shot, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"captura=$Shot"
