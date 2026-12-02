param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe',
    [string]$Tag = 'tabs',
    [int]$X = 1618,
    [int]$Y = 80,
    [int]$CX = -1,
    [int]$CY = -1,
    [switch]$SoloCaptura,
    [switch]$SinFullscreen
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class WT {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int idx);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h, out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right-r.Left, r.Bottom-r.Top); }
}
"@
Add-Type -AssemblyName System.Drawing
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'

function Captura([string]$nombre, [IntPtr]$ventana) {
    Start-Sleep -Milliseconds 600
    $r = New-Object WT+RECT
    [void][WT]::GetWindowRect($ventana, [ref]$r)
    $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $png = Join-Path $dir ("$Tag-" + $nombre + ".png")
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    "captura: $png ($w x $h)"
}

$script:hostWin = [IntPtr]::Zero
$proc = Start-Process -FilePath $Exe -PassThru
$t0 = [DateTime]::Now
while (($script:hostWin -eq [IntPtr]::Zero) -and (([DateTime]::Now - $t0).TotalMilliseconds -lt 15000)) {
    [void][WT]::EnumWindows([WT+EnumProc]{ param($h,$l) if([WT]::Pid($h) -eq $proc.Id -and [WT]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 25
}
Start-Sleep -Seconds 6
function AlFrente {
    [void][WT]::SetWindowPos($script:hostWin, [IntPtr](-1), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
    [void][WT]::ShowWindow($script:hostWin, 5)
    [void][WT]::BringWindowToTop($script:hostWin)
    [void][WT]::SetForegroundWindow($script:hostWin)
    Start-Sleep -Milliseconds 600
}

if (-not $SinFullscreen) {
    [void][WT]::PostMessageW($script:hostWin, 0x0111, [IntPtr]0x5103, [IntPtr]::Zero)
    Start-Sleep -Seconds 3
}
AlFrente
"host: $([WT]::Rect($script:hostWin))"
Captura 'a-fullscreen' $script:hostWin

if (-not $SoloCaptura) {
    if (($CX -ge 0) -and ($CY -ge 0)) {
        $origen = New-Object WT+POINT
        [void][WT]::ClientToScreen($script:hostWin, [ref]$origen)
        $X = $origen.X + $CX
        $Y = $origen.Y + $CY
        "cliente ($CX,$CY) -> pantalla ($X,$Y) [origen $($origen.X),$($origen.Y)]"
    }
    "--- clic en ($X,$Y) ---"
    [void][WT]::SetCursorPos($X, $Y)
    Start-Sleep -Milliseconds 250
    [void][WT]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [void][WT]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 900
    Captura 'b-tras-clic' $script:hostWin
    "host tras clic: $([WT]::Rect($script:hostWin))"
}

[void][WT]::SetWindowPos($script:hostWin, [IntPtr](-2), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
[void][WT]::PostMessageW($script:hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"cerrado: $($proc.HasExited)"
if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force
"fin"
