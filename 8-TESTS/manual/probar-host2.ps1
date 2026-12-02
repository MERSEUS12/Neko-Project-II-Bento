param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe',
    [string]$Tag = 'host'
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class WH {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int idx);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint f);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int data, UIntPtr extra);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Txt(IntPtr h){ var b=new StringBuilder(256); GetWindowTextW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h, out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right-r.Left, r.Bottom-r.Top); }
    public static string Cli(IntPtr h){ RECT r; GetClientRect(h, out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
    public static long St(IntPtr h){ return GetWindowLongPtr(h,-16).ToInt64(); }
}
"@

Add-Type -AssemblyName System.Drawing
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'

function Captura([string]$nombre) {
    Start-Sleep -Milliseconds 700
    $r = New-Object WH+RECT
    [void][WH]::GetWindowRect($script:hostWin, [ref]$r)
    $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
    if ($w -le 0 -or $h -le 0) { return "sin ventana para capturar" }
    # El navegador puede quedar por delante: subir el contenedor solo para la
    # captura y devolverlo a su posicion Z normal despues.
    [void][WH]::SetWindowPos($script:hostWin, [IntPtr](-1), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
    [void][WH]::BringWindowToTop($script:hostWin)
    [void][WH]::SetForegroundWindow($script:hostWin)
    Start-Sleep -Milliseconds 600
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $png = Join-Path $dir ("$Tag-" + $nombre + ".png")
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    [void][WH]::SetWindowPos($script:hostWin, [IntPtr](-2), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
    "captura: $png ($w x $h)"
}

$script:hostWin = [IntPtr]::Zero
$proc = Start-Process -FilePath $Exe -PassThru
$t0 = [DateTime]::Now

# 1) Arranque: medir cuando aparece la ventana y cuando el hijo esta listo.
$primeraVista = -1
$hijoListo = -1
$rectAlVer = ''
$muestras = New-Object System.Collections.Generic.List[string]
for ($i = 0; $i -lt 400; $i++) {
    if ($script:hostWin -eq [IntPtr]::Zero) {
        [void][WH]::EnumWindows([WH+EnumProc]{ param($h,$l) if([WH]::Pid($h) -eq $proc.Id -and [WH]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
    }
    $ms = [int]([DateTime]::Now - $t0).TotalMilliseconds
    if ($script:hostWin -ne [IntPtr]::Zero) {
        $visible = [WH]::IsWindowVisible($script:hostWin)
        if ($visible -and $primeraVista -lt 0) {
            $primeraVista = $ms
            $rectAlVer = [WH]::Rect($script:hostWin)
            $muestras.Add("t=$ms ventana visible $rectAlVer")
        }
        if ($hijoListo -lt 0) {
            $vp = [IntPtr]::Zero
            [void][WH]::EnumChildWindows($script:hostWin, [WH+EnumProc]{ param($h,$l) if([WH]::Cls($h) -eq 'GamingOverlayHostViewport'){ $script:vp = $h }; return $true }, [IntPtr]::Zero)
            if ($script:vp -ne [IntPtr]::Zero) {
                $ch = [IntPtr]::Zero
                [void][WH]::EnumChildWindows($script:vp, [WH+EnumProc]{ param($h,$l) if([WH]::Cls($h) -eq 'NP2-MainWindow'){ $script:ch = $h }; return $true }, [IntPtr]::Zero)
                if ($script:ch -ne [IntPtr]::Zero) { $hijoListo = $ms }
            }
        }
    }
    if ($primeraVista -ge 0 -and $hijoListo -ge 0) { break }
    Start-Sleep -Milliseconds 25
}
"primera vista: t=$primeraVista ms ($rectAlVer)"
"hijo NP2 listo: t=$hijoListo ms"
$muestras | ForEach-Object { $_ }

# 2) estado estable
Start-Sleep -Seconds 6
function Hijo {
    $script:vp = [IntPtr]::Zero
    $script:ch = [IntPtr]::Zero
    [void][WH]::EnumChildWindows($script:hostWin, [WH+EnumProc]{ param($h,$l) if([WH]::Cls($h) -eq 'GamingOverlayHostViewport'){ $script:vp = $h }; return $true }, [IntPtr]::Zero)
    [void][WH]::EnumChildWindows($script:vp, [WH+EnumProc]{ param($h,$l) if([WH]::Cls($h) -eq 'NP2-MainWindow'){ $script:ch = $h }; return $true }, [IntPtr]::Zero)
    [PSCustomObject]@{ Viewport = $script:vp; Child = $script:ch }
}
function Estado([string]$etiqueta) {
    $o = Hijo
    "{0,-14} host={1} cliente={2} viewport={3} hijo={4} style=0x{5:X8}" -f $etiqueta, [WH]::Rect($script:hostWin), [WH]::Cli($script:hostWin), [WH]::Rect($o.Viewport), [WH]::Rect($o.Child), [WH]::St($o.Child)
}
Estado 'estable'
[void][WH]::ShowWindow($script:hostWin, 5)
[void][WH]::BringWindowToTop($script:hostWin)
[void][WH]::SetForegroundWindow($script:hostWin)
Captura 'a-arranque'

# 3) fullscreen
"--- 0x5103 fullscreen ---"
[void][WH]::PostMessageW($script:hostWin, 0x0111, [IntPtr]0x5103, [IntPtr]::Zero)
Start-Sleep -Seconds 3
Estado 'fullscreen'
Captura 'b-fullscreen'

"--- clic real en el slider de brillo del overlay (no debe alterar la geometria) ---"
[void][WH]::SetCursorPos(1665, 530)
Start-Sleep -Milliseconds 200
[void][WH]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 80
[void][WH]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 800
Estado 'tras-clic'
Captura 'c-tras-clic'

"--- 0x5102 ventana ---"
[void][WH]::PostMessageW($script:hostWin, 0x0111, [IntPtr]0x5102, [IntPtr]::Zero)
Start-Sleep -Seconds 3
Estado 'vuelta'

# 4) cierre
"--- WM_CLOSE ---"
$tCierre = [DateTime]::Now
[void][WH]::PostMessageW($script:hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
$visibleTras = $true
while (-not $proc.HasExited -and ([DateTime]::Now - $tCierre).TotalMilliseconds -lt 12000) {
    Start-Sleep -Milliseconds 50
    if ($proc.HasExited) { break }
    if (-not [WH]::IsWindowVisible($script:hostWin)) { $visibleTras = $false }
}
$msCierre = [int](([DateTime]::Now - $tCierre).TotalMilliseconds)
"cerrado={0} en {1} ms; ventana visible durante el cierre={2}" -f $proc.HasExited, $msCierre, $visibleTras

Start-Sleep -Milliseconds 800
$restos = @()
[void][WH]::EnumWindows([WH+EnumProc]{
    param($h,$l)
    if ([WH]::IsWindowVisible($h) -and [WH]::Txt($h).Length -gt 0) { $script:restos += ("0x{0:X} {1} '{2}' {3}" -f $h.ToInt64(), [WH]::Cls($h), [WH]::Txt($h), [WH]::Rect($h)) }
    return $true
}, [IntPtr]::Zero)
"--- ventanas visibles con titulo tras el cierre (top-level del escritorio) ---"
$restos | Where-Object { $_ -notmatch 'Program Manager|Configuraci|NVIDIA|Microsoft Text Input' } | ForEach-Object { $_ }

Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | ForEach-Object { "NP2kai sigue vivo pid=$($_.Id)"; Stop-Process -Id $_.Id -Force }
if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
"fin"
