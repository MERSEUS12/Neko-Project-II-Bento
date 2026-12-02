param(
    [string]$Emu = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe',
    [string]$Tag = 'd3d'
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W7 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll", EntryPoint="CreateWindowExW", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern IntPtr CreateWindowEx(uint ex, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
    [DllImport("user32.dll")] public static extern bool DestroyWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool UpdateWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint f);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h,out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
    public static string Cli(IntPtr h){ RECT r; GetClientRect(h,out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
    public static long St(IntPtr h){ return GetWindowLongPtr(h,-16).ToInt64(); }
    public static string Par(IntPtr h){ return String.Format("GetParent=0x{0:X} GA_PARENT=0x{1:X}", GetParent(h).ToInt64(), GetAncestor(h,1).ToInt64()); }
}
"@

Add-Type -AssemblyName System.Drawing
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'

$parent = [W7]::CreateWindowEx(0x8, "STATIC", "NP2 parent test", 0x10CF0000, 0, 0, 1920, 1080, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
if ($parent -eq [IntPtr]::Zero) { throw "no se pudo crear la ventana padre" }
[void][W7]::ShowWindow($parent, 1)
[void][W7]::UpdateWindow($parent)

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Emu
$psi.Arguments = "/parenthwnd:$($parent.ToInt64())"
$psi.WorkingDirectory = Split-Path $Emu
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)

$child = [IntPtr]::Zero
for ($i = 0; $i -lt 40 -and $child -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 400
    [void][W7]::EnumChildWindows($parent, [W7+EnumProc]{ param($h,$l) if([W7]::Cls($h) -eq 'NP2-MainWindow'){ $script:child = $h }; return $true }, [IntPtr]::Zero)
}
if ($child -eq [IntPtr]::Zero) { throw "sin ventana hija" }
Start-Sleep -Seconds 4
"antes: hijo=$([W7]::Rect($child)) cliente=$([W7]::Cli($child)) style=0x{0:X8}" -f [W7]::St($child)

function Captura([string]$nombre) {
    [void][W7]::ShowWindow($parent, 5)
    [void][W7]::BringWindowToTop($parent)
    [void][W7]::SetForegroundWindow($parent)
    Start-Sleep -Milliseconds 800
    $bmp = New-Object System.Drawing.Bitmap(1920, 1080)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 0, 0, 0, (New-Object System.Drawing.Size(1920, 1080)))
    $png = Join-Path $dir ("$Tag-" + $nombre + ".png")
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    "captura: $png"
}

Captura 'a-ventana'

"--- IDM_FULLSCREEN (40502) ---"
[void][W7]::PostMessageW($child, 0x0111, [IntPtr]40502, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"fullscreen: hijo=$([W7]::Rect($child)) cliente=$([W7]::Cli($child)) style=0x{0:X8} {1}" -f [W7]::St($child), [W7]::Par($child)
Start-Sleep -Seconds 2
"fullscreen+2s: {0}" -f [W7]::Par($child)
Captura 'b-fullscreen'

"--- IDM_WINDOW (40501) ---"
[void][W7]::PostMessageW($child, 0x0111, [IntPtr]40501, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"vuelta: hijo=$([W7]::Rect($child)) cliente=$([W7]::Cli($child)) style=0x{0:X8}" -f [W7]::St($child)

[void][W7]::PostMessageW($child, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
$t0 = Get-Date
while (-not $proc.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 8) { Start-Sleep -Milliseconds 100 }
"cerrado={0} en {1:N0} ms" -f $proc.HasExited, ((Get-Date)-$t0).TotalMilliseconds
if (-not $proc.HasExited) { $proc.Kill() }
[void][W7]::DestroyWindow($parent)
"fin"
