param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\GamingOverlayHost.exe',
    [int]$EsperaAntesMs = 6000,
    [int]$EsperaFullMs = 6000,
    [int]$EsperaWindowedMs = 5000
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W4 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int idx);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Txt(IntPtr h){ var b=new StringBuilder(256); GetWindowTextW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h, out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right-r.Left, r.Bottom-r.Top); }
    public static string Cli(IntPtr h){ RECT r; GetClientRect(h, out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
    public static long St(IntPtr h){ return GetWindowLongPtr(h,-16).ToInt64(); }
    public static string Dec(long s){
        var b=new StringBuilder();
        if((s&0x40000000L)!=0)b.Append(" CHILD");
        if((s&0x10000000L)!=0)b.Append(" VISIBLE");
        if((s&0x00C00000L)!=0)b.Append(" CAPTION");
        if((s&0x00080000L)!=0)b.Append(" SYSMENU");
        if((s&0x00040000L)!=0)b.Append(" THICKFRAME");
        if((s&0x00020000L)!=0)b.Append(" MINBOX");
        if((s&0x00010000L)!=0)b.Append(" MAXBOX");
        if((s&0x80000000L)!=0)b.Append(" POPUP");
        return b.ToString();
    }
}
"@

$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$hostProg = Start-Process -FilePath $Exe -PassThru
Start-Sleep -Milliseconds 1200
$hostWin = [IntPtr]::Zero
[void][W4]::EnumWindows([W4+EnumProc]{ param($h,$l) if([W4]::Pid($h) -eq $hostProg.Id -and [W4]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
$viewport = [IntPtr]::Zero
[void][W4]::EnumChildWindows($hostWin, [W4+EnumProc]{ param($h,$l) if([W4]::Cls($h) -eq 'GamingOverlayHostViewport'){ $script:viewport = $h }; return $true }, [IntPtr]::Zero)
"host=0x{0:X} viewport=0x{1:X}" -f $hostWin.ToInt64(), $viewport.ToInt64()

function Get-Child { 
    $script:child = [IntPtr]::Zero
    [void][W4]::EnumChildWindows($viewport, [W4+EnumProc]{ param($h,$l) if([W4]::Cls($h) -eq 'NP2-MainWindow'){ $script:child = $h }; return $true }, [IntPtr]::Zero)
    return $script:child
}

function Estado([string]$etiqueta) {
    $c = Get-Child
    if ($c -eq [IntPtr]::Zero) { "$etiqueta  host=$([W4]::Rect($hostWin)) child=AUSENTE"; return }
    $st = [W4]::St($c)
    "$etiqueta  host=$([W4]::Rect($hostWin)) clienteHost=$([W4]::Cli($hostWin)) viewport=$([W4]::Rect($viewport)) hijo=$([W4]::Rect($c)) style=0x{0:X8}{1}" -f $st, [W4]::Dec($st)
}

function Captura([string]$nombre) {
    try {
        [void][W4]::ShowWindow($hostWin, 5); [void][W4]::BringWindowToTop($hostWin); [void][W4]::SetForegroundWindow($hostWin)
        Start-Sleep -Milliseconds 800
        Add-Type -AssemblyName System.Drawing
        $r = New-Object W4+RECT
        # rect de pantalla via GetWindowRect
        $tmp = [W4]::Rect($hostWin)
        $m = [regex]::Matches($tmp, '\d+')
        $x=[int]$m[0].Value; $y=[int]$m[1].Value; $w=[int]$m[2].Value; $h=[int]$m[3].Value
        $bmp = New-Object System.Drawing.Bitmap($w, $h)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
        $png = Join-Path $dir ("fs-" + $nombre + "-" + (Get-Date -Format 'HHmmss') + ".png")
        $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
        $g.Dispose(); $bmp.Dispose()
        "captura: $png ($w x $h)"
    } catch { "captura fallida: " + $_.Exception.Message }
}

Start-Sleep -Milliseconds $EsperaAntesMs
Estado 'inicial   '
Captura 'inicial'

"--- comando kMenuFullscreen (0x5103) ---"
[void][W4]::PostMessageW($hostWin, 0x0111, [IntPtr]0x5103, [IntPtr]::Zero)
$fin = (Get-Date).AddMilliseconds($EsperaFullMs)
while ((Get-Date) -lt $fin) { Start-Sleep -Milliseconds 400; Estado 'fullscreen' }
Captura 'fullscreen'

"--- comando kMenuWindowed (0x5102) ---"
[void][W4]::PostMessageW($hostWin, 0x0111, [IntPtr]0x5102, [IntPtr]::Zero)
$fin = (Get-Date).AddMilliseconds($EsperaWindowedMs)
while ((Get-Date) -lt $fin) { Start-Sleep -Milliseconds 400; Estado 'windowed  ' }
Captura 'windowed'

"--- cerrando ---"
[void][W4]::PostMessageW($hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 7
if (-not $hostProg.HasExited) { Stop-Process -Id $hostProg.Id -Force -ErrorAction SilentlyContinue }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
"cerrado"
