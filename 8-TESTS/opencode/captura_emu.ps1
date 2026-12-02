Add-Type -AssemblyName System.Drawing
$src = @"
using System;
using System.Runtime.InteropServices;
public class Shot {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr GetWindowDC(IntPtr h);
  [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("gdi32.dll")] public static extern bool BitBlt(IntPtr d, int x, int y, int w, int h, IntPtr s, int sx, int sy, int rop);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
Add-Type -TypeDefinition $src

function Captura($pid_, $salida, $metodo) {
  $p = Get-Process -Id $pid_ -ErrorAction SilentlyContinue
  if (-not $p) { return "sin proceso $pid_" }
  $h = $p.MainWindowHandle
  if ($h -eq 0) { return "sin ventana principal" }
  $r = New-Object Shot+RECT
  [Shot]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $hh)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  if ($metodo -eq "print") {
    [Shot]::PrintWindow($h, $hdc, 2) | Out-Null
  } else {
    $wdc = [Shot]::GetWindowDC($h)
    [Shot]::BitBlt($hdc, 0, 0, $w, $hh, $wdc, 0, 0, 0x00CC0020) | Out-Null
    [Shot]::ReleaseDC($h, $wdc) | Out-Null
  }
  $g.ReleaseHdc($hdc)
  $g.Dispose()
  $bmp.Save($salida, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  return "$metodo -> $salida (${w}x${hh})"
}

$pid_ = (Get-Process -Name np21nt -ErrorAction SilentlyContinue | Select-Object -First 1).Id
if (-not $pid_) { "no hay np21nt en ejecucion" } else {
  "PID: $pid_"
  Captura $pid_ "C:\Users\MERSEUS\AppData\Local\Temp\opencode\emu_print.png" "print"
  Captura $pid_ "C:\Users\MERSEUS\AppData\Local\Temp\opencode\emu_bitblt.png" "bitblt"
}
