param(
    [string]$Emu = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\NP21kai_windows.exe'
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W8 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll", EntryPoint="CreateWindowExW", CharSet=CharSet.Unicode)]
    public static extern IntPtr CreateWindowEx(uint ex, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
    [DllImport("user32.dll")] public static extern bool DestroyWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool UpdateWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern IntPtr SetWindowLongPtr(IntPtr h, int i, IntPtr v);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h,out r); return String.Format("({0},{1}) {2}x{3}", r.Left, r.Top, r.Right-r.Left, r.Bottom-r.Top); }
    public static string Cli(IntPtr h){ RECT r; GetClientRect(h,out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
}

public class Dpi {
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
}
"@

# Sin DPI virtualization para que las coordenadas coincidan con la captura.
try { [void][Dpi]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch {}

$parent = [W8]::CreateWindowEx(0, "STATIC", "NP2 fill test", 0x10CF0000, 0, 0, 1920, 1080, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
[void][W8]::ShowWindow($parent, 5)
[void][W8]::UpdateWindow($parent)
[void][W8]::SetForegroundWindow($parent)
"padre=0x{0:X} {1} cliente={2}" -f $parent.ToInt64(), [W8]::Rect($parent), [W8]::Cli($parent)

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Emu
$psi.Arguments = "/parenthwnd:$($parent.ToInt64())"
$psi.WorkingDirectory = Split-Path $Emu
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)

$child = [IntPtr]::Zero
for ($i = 0; $i -lt 40 -and $child -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 400
    [void][W8]::EnumChildWindows($parent, [W8+EnumProc]{ param($h,$l) if([W8]::Cls($h) -eq 'NP2-MainWindow'){ $script:child = $h }; return $true }, [IntPtr]::Zero)
}
if ($child -eq [IntPtr]::Zero) { throw 'sin ventana hija' }
Start-Sleep -Seconds 4
"hija nativa: {0} cliente={1} style=0x{2:X8}" -f [W8]::Rect($child), [W8]::Cli($child), [W8]::GetWindowLongPtr($child,-16).ToInt64()

Add-Type -AssemblyName System.Drawing
function Captura([string]$nombre) {
    [void][W8]::SetWindowPos($parent, [IntPtr](-1), 0, 0, 0, 0, 0x0003)  # HWND_TOPMOST, NOMOVE|NOSIZE
    [void][W8]::SetForegroundWindow($parent)
    Start-Sleep -Milliseconds 900
    $bmp = New-Object System.Drawing.Bitmap(1920, 1080)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 0, 0, 0, (New-Object System.Drawing.Size(1920, 1080)))
    $dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'
    $png = Join-Path $dir ("fill-" + $nombre + ".png")
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    "captura: $png"
}

Captura 'antes'

"--- SetWindowPos hijo a 1920x1080 (sin tocar estilo) ---"
[void][W8]::SetWindowPos($child, [IntPtr]::Zero, 0, 0, 1920, 1080, 0x0014)
$t0 = Get-Date
$prev = ''
while (((Get-Date) - $t0).TotalMilliseconds -lt 2500) {
    $s = "t={0,5} hija={1} cliente={2}" -f [int]((Get-Date)-$t0).TotalMilliseconds, [W8]::Rect($child), [W8]::Cli($child)
    if ($s -ne $prev) { $s; $prev = $s }
    Start-Sleep -Milliseconds 50
}
Captura 'tras-resize'

"--- cierre ---"
[void][W8]::PostMessageW($child, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 8
if (-not $proc.HasExited) { $proc.Kill() }
[void][W8]::DestroyWindow($parent)
"fin"
