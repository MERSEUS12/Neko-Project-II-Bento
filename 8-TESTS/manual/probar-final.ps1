param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe',
    [string]$Tag = 'fin',
    [ValidateSet('ventana','fullscreen')][string]$CerrarEn = 'ventana'
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class WF {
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
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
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

function VentanasVisibles {
    $lista = New-Object System.Collections.Generic.List[object]
    [void][WF]::EnumWindows([WF+EnumProc]{
        param($h,$l)
        if ([WF]::IsWindowVisible($h)) {
            $lista.Add([PSCustomObject]@{
                Hwnd = ('0x{0:X}' -f $h.ToInt64())
                Pid = [WF]::Pid($h)
                Cls = [WF]::Cls($h)
                Txt = [WF]::Txt($h)
                Rect = [WF]::Rect($h)
            })
        }
        return $true
    }, [IntPtr]::Zero)
    return $lista
}

function Captura([string]$nombre, [IntPtr]$ventana) {
    Start-Sleep -Milliseconds 500
    $r = New-Object WF+RECT
    [void][WF]::GetWindowRect($ventana, [ref]$r)
    $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
    if ($w -le 0 -or $h -le 0) { return "sin ventana para capturar" }
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $png = Join-Path $dir ("$Tag-" + $nombre + ".png")
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    "captura: $png ($w x $h)"
}

function CapturaRegion([string]$nombre, [int]$x, [int]$y, [int]$w, [int]$h) {
    if ($w -le 0 -or $h -le 0) { return 'region invalida' }
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
    $png = Join-Path $dir ("$Tag-" + $nombre + ".png")
    $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    $media = 0.0
    $suma = 0.0
    for ($i = 0; $i -lt $w; $i += 17) {
        for ($j = 0; $j -lt $h; $j += 17) {
            $c = $bmp.GetPixel($i, $j)
            $suma += ($c.R + $c.G + $c.B); $media += 1
        }
    }
    $g.Dispose(); $bmp.Dispose()
    "captura: $png ($w x $h) brillo medio=$([int]($suma/[Math]::Max(1,$media)))"
}

$script:hostWin = [IntPtr]::Zero
$antes = VentanasVisibles
"ventanas visibles antes: $($antes.Count)"
$proc = Start-Process -FilePath $Exe -PassThru

$t0 = [DateTime]::Now
$primeraVista = -1
$rectAlVer = ''
for ($i = 0; $i -lt 400; $i++) {
    if ($script:hostWin -eq [IntPtr]::Zero) {
        [void][WF]::EnumWindows([WF+EnumProc]{ param($h,$l) if([WF]::Pid($h) -eq $proc.Id -and [WF]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
    }
    if ($script:hostWin -ne [IntPtr]::Zero -and [WF]::IsWindowVisible($script:hostWin)) {
        $primeraVista = [int]([DateTime]::Now - $t0).TotalMilliseconds
        $rectAlVer = [WF]::Rect($script:hostWin)
        break
    }
    Start-Sleep -Milliseconds 15
}
"primera vista: t=$primeraVista ms ($rectAlVer)"

Start-Sleep -Seconds 6
function Hijo {
    $script:vp = [IntPtr]::Zero
    $script:ch = [IntPtr]::Zero
    [void][WF]::EnumChildWindows($script:hostWin, [WF+EnumProc]{ param($h,$l) if([WF]::Cls($h) -eq 'GamingOverlayHostViewport'){ $script:vp = $h }; return $true }, [IntPtr]::Zero)
    [void][WF]::EnumChildWindows($script:vp, [WF+EnumProc]{ param($h,$l) if([WF]::Cls($h) -eq 'NP2-MainWindow'){ $script:ch = $h }; return $true }, [IntPtr]::Zero)
    [PSCustomObject]@{ Viewport = $script:vp; Child = $script:ch }
}
function AlFrente {
    [void][WF]::SetWindowPos($script:hostWin, [IntPtr](-1), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
    [void][WF]::ShowWindow($script:hostWin, 5)
    [void][WF]::BringWindowToTop($script:hostWin)
    [void][WF]::SetForegroundWindow($script:hostWin)
    Start-Sleep -Milliseconds 500
    "primer plano: host=$([IntPtr]::Equals([WF]::GetForegroundWindow(), $script:hostWin))"
}
function Estado([string]$etiqueta) {
    $o = Hijo
    "{0,-16} host={1} cliente={2} viewport={3} hijo={4} style=0x{5:X8}" -f $etiqueta, [WF]::Rect($script:hostWin), [WF]::Cli($script:hostWin), [WF]::Rect($o.Viewport), [WF]::Rect($o.Child), [WF]::St($o.Child)
}

[void][WF]::ShowWindow($script:hostWin, 5)
[void][WF]::BringWindowToTop($script:hostWin)
[void][WF]::SetForegroundWindow($script:hostWin)
Estado 'estable'
Captura 'a-ventana' $script:hostWin
$rInicial = New-Object WF+RECT
[void][WF]::GetWindowRect($script:hostWin, [ref]$rInicial)
$aInicial = (Hijo).Child
$gInicial = [WF]::Rect($aInicial)
$gHostInicial = [WF]::Rect($script:hostWin)

"--- Ctrl+F1 ocultar overlay ---"
[void][WF]::keybd_event(0x11, 0, 0, [UIntPtr]::Zero)
[void][WF]::keybd_event(0x70, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 120
[void][WF]::keybd_event(0x70, 0, 2, [UIntPtr]::Zero)
[void][WF]::keybd_event(0x11, 0, 2, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 900
Estado 'overlay-oculto'
"geometria hijo igual: $([WF]::Rect($aInicial) -eq $gInicial)"
Captura 'b-overlay-oculto' $script:hostWin

"--- Ctrl+F1 mostrar overlay ---"
[void][WF]::keybd_event(0x11, 0, 0, [UIntPtr]::Zero)
[void][WF]::keybd_event(0x70, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 120
[void][WF]::keybd_event(0x70, 0, 2, [UIntPtr]::Zero)
[void][WF]::keybd_event(0x11, 0, 2, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 900
Estado 'overlay-visible'
"geometria hijo igual: $([WF]::Rect($aInicial) -eq $gInicial)"

"--- 0x5103 fullscreen ---"
[void][WF]::PostMessageW($script:hostWin, 0x0111, [IntPtr]0x5103, [IntPtr]::Zero)
Start-Sleep -Seconds 3
Estado 'fullscreen'
Captura 'c-fullscreen' $script:hostWin

"--- arrastre real del slider de brillo y clic en el switch CRT ---"
AlFrente
$gAntesClic = [WF]::Rect((Hijo).Child)
[void][WF]::SetCursorPos(1600, 530)
Start-Sleep -Milliseconds 250
[void][WF]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 150
foreach ($x in 1620, 1650, 1680, 1710, 1740) { [void][WF]::SetCursorPos($x, 530); Start-Sleep -Milliseconds 110 }
[void][WF]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 700
[void][WF]::SetCursorPos(1850, 123)
Start-Sleep -Milliseconds 250
[void][WF]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 80
[void][WF]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 900
"geometria hijo intacta tras interactuar: $([WF]::Rect((Hijo).Child) -eq $gAntesClic)"
Estado 'tras-clics'
Captura 'd-tras-clics' $script:hostWin

if ($CerrarEn -eq 'ventana') {
    "--- 0x5102 ventana ---"
    [void][WF]::PostMessageW($script:hostWin, 0x0111, [IntPtr]0x5102, [IntPtr]::Zero)
    Start-Sleep -Seconds 3
    Estado 'vuelta'
    "vuelta exacta a geometria inicial: host=$([WF]::Rect($script:hostWin) -eq $gHostInicial) hijo=$([WF]::Rect((Hijo).Child) -eq $gInicial)"
    Captura 'e-vuelta' $script:hostWin
}

[void][WF]::SetWindowPos($script:hostWin, [IntPtr](-2), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
Start-Sleep -Milliseconds 300
"--- WM_CLOSE (cerrando en $CerrarEn) ---"
$rCierre = New-Object WF+RECT
[void][WF]::GetWindowRect($script:hostWin, [ref]$rCierre)
$tCierre = [DateTime]::Now
[void][WF]::PostMessageW($script:hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
$visibleAlCerrar = $true
while (-not $proc.HasExited -and ([DateTime]::Now - $tCierre).TotalMilliseconds -lt 12000) {
    Start-Sleep -Milliseconds 20
    if ($proc.HasExited) { break }
    if (-not [WF]::IsWindow($script:hostWin) -or -not [WF]::IsWindowVisible($script:hostWin)) { $visibleAlCerrar = $false }
}
$msCierre = [int](([DateTime]::Now - $tCierre).TotalMilliseconds)
"cerrado={0} en {1} ms; quedo visible durante el cierre={2}" -f $proc.HasExited, $msCierre, $visibleAlCerrar

$restosNP2 = Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue
"procesos NP2kai vivos: $(@($restosNP2).Count)"
if ($restosNP2) { $restosNP2 | ForEach-Object { "  pid=$($_.Id)"; Stop-Process -Id $_.Id -Force } }
if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }

Start-Sleep -Milliseconds 600
$despues = VentanasVisibles
$nuevas = $despues | Where-Object {
    $hwndActual = $_.Hwnd
    -not ($antes | Where-Object { $_.Hwnd -eq $hwndActual })
}
"ventanas visibles despues: $($despues.Count); nuevas respecto a la linea base: $($nuevas.Count)"
$nuevas | ForEach-Object { "  0x{0} pid={1} {2} '{3}' {4}" -f $_.Hwnd, $_.Pid, $_.Cls, $_.Txt, $_.Rect }

$muertas = $nuevas | Where-Object { -not (Get-Process -Id $_.Pid -ErrorAction SilentlyContinue) }
"ventanas nuevas de procesos ya terminados (fantasmas): $(@($muertas).Count)"
$muertas | ForEach-Object { "  {0} {1} '{2}' {3}" -f $_.Hwnd, $_.Cls, $_.Txt, $_.Rect }

CapturaRegion 'f-escritorio-tras-cierre' $rCierre.Left $rCierre.Top ($rCierre.Right - $rCierre.Left) ($rCierre.Bottom - $rCierre.Top)
"fin"
