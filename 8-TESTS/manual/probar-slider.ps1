param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe',
    [string]$Tag = 'slider'
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class WS {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, int data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h, out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right-r.Left, r.Bottom-r.Top); }
}
"@
Add-Type -AssemblyName System.Drawing
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'

function Captura([string]$nombre, [IntPtr]$ventana) {
    Start-Sleep -Milliseconds 400
    $r = New-Object WS+RECT
    [void][WS]::GetWindowRect($ventana, [ref]$r)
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
    [void][WS]::EnumWindows([WS+EnumProc]{ param($h,$l) if([WS]::Pid($h) -eq $proc.Id -and [WS]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 25
}
Start-Sleep -Seconds 6
function AlFrente {
    # Un proceso en segundo plano no puede robar el foco: subirlo a topmost y
    # forzar el primer plano es lo unico que garantiza que los clics lleguen.
    [void][WS]::SetWindowPos($script:hostWin, [IntPtr](-1), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
    [void][WS]::ShowWindow($script:hostWin, 5)
    [void][WS]::BringWindowToTop($script:hostWin)
    [void][WS]::SetForegroundWindow($script:hostWin)
    Start-Sleep -Milliseconds 600
    "primer plano: host=$([IntPtr]::Equals([WS]::GetForegroundWindow(), $script:hostWin))"
}
AlFrente
"host: $([WS]::Rect($script:hostWin))"
Captura 'a-antes' $script:hostWin

# Arrastre del slider de brillo: pulsar, mover y soltar.
AlFrente
[void][WS]::SetCursorPos(1600, 530)
Start-Sleep -Milliseconds 300
[void][WS]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 200
foreach ($x in 1620, 1650, 1680, 1710) {
    [void][WS]::SetCursorPos($x, 530)
    Start-Sleep -Milliseconds 120
}
[void][WS]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 900
Captura 'b-tras-arrastre' $script:hostWin

# Interruptor CRT: un clic simple sobre el switch.
AlFrente
[void][WS]::SetCursorPos(1850, 123)
Start-Sleep -Milliseconds 250
[void][WS]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 80
[void][WS]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
Start-Sleep -Milliseconds 900
Captura 'c-tras-switch' $script:hostWin

"proceso vivo: $(-not $proc.HasExited)"
[void][WS]::SetWindowPos($script:hostWin, [IntPtr](-2), 0, 0, 0, 0, 0x0001 -bor 0x0002 -bor 0x0010)
[void][WS]::PostMessageW($script:hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"cerrado: $($proc.HasExited)"
if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force
"fin"
