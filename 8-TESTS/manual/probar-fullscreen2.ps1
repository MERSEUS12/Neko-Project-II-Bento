param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\GamingOverlayHost.exe'
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W9 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h,out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right-r.Left, r.Bottom-r.Top); }
    public static string Cli(IntPtr h){ RECT r; GetClientRect(h,out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
}
"@

Add-Type -AssemblyName System.Drawing
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'

$proc = Start-Process -FilePath $Exe -PassThru
$hostWin = [IntPtr]::Zero
$viewport = [IntPtr]::Zero
for ($i = 0; $i -lt 40 -and $hostWin -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 200
    [void][W9]::EnumWindows([W9+EnumProc]{ param($h,$l) if([W9]::Pid($h) -eq $proc.Id -and [W9]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
}
[void][W9]::EnumChildWindows($hostWin, [W9+EnumProc]{ param($h,$l) if([W9]::Cls($h) -eq 'GamingOverlayHostViewport'){ $script:viewport = $h }; return $true }, [IntPtr]::Zero)
Start-Sleep -Seconds 5
$child = [IntPtr]::Zero
[void][W9]::EnumChildWindows($viewport, [W9+EnumProc]{ param($h,$l) if([W9]::Cls($h) -eq 'NP2-MainWindow'){ $script:child = $h }; return $true }, [IntPtr]::Zero)
"host={0} viewport={1} hijo={2}" -f [W9]::Rect($hostWin), [W9]::Rect($viewport), [W9]::Rect($child)

function Captura([string]$nombre) {
    [void][W9]::ShowWindow($hostWin, 5)
    [void][W9]::BringWindowToTop($hostWin)
    [void][W9]::SetForegroundWindow($hostWin)
    Start-Sleep -Milliseconds 900
    $bmp = New-Object System.Drawing.Bitmap(1920, 1080)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 0, 0, 0, (New-Object System.Drawing.Size(1920, 1080)))
    $png = Join-Path $dir ("fs2-" + $nombre + ".png")
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    "captura: $png"
}

"--- kMenuFullscreen al host (0x5103) ---"
[void][W9]::PostMessageW($hostWin, 0x0111, [IntPtr]0x5103, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"host={0} viewport={1} hijo={2}" -f [W9]::Rect($hostWin), [W9]::Rect($viewport), [W9]::Rect($child)
Captura 'a-fullscreen-sin-tocar-hijo'

"--- SetWindowPos hijo 1920x1080 ---"
[void][W9]::SetWindowPos($child, [IntPtr]::Zero, 0, 0, 1920, 1080, 0x0014)
Start-Sleep -Seconds 2
"host={0} viewport={1} hijo={2}" -f [W9]::Rect($hostWin), [W9]::Rect($viewport), [W9]::Rect($child)
Captura 'b-hijo-a-monitor'

"--- salir de fullscreen (0x5102) ---"
[void][W9]::PostMessageW($hostWin, 0x0111, [IntPtr]0x5102, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"host={0} viewport={1} hijo={2}" -f [W9]::Rect($hostWin), [W9]::Rect($viewport), [W9]::Rect($child)
Captura 'c-vuelta-ventana'

"--- cierre ---"
[void][W9]::PostMessageW($hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 9
if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
"fin"
