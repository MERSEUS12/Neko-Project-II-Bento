param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\GamingOverlayHost.exe',
    [int]$DuracionMs = 14000,
    [int]$CapturaEnMs = 9000
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W3 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int idx);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Txt(IntPtr h){ var b=new StringBuilder(256); GetWindowTextW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h, out r); return String.Format("({0},{1}) {2}x{3}", r.Left, r.Top, r.Right-r.Left, r.Bottom-r.Top); }
    public static RECT Rc(IntPtr h){ RECT r; GetWindowRect(h, out r); return r; }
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

$host0 = Start-Process -FilePath $Exe -PassThru
$t0 = [DateTime]::Now
$eventos = New-Object System.Collections.Generic.List[string]
$estado = @{}
$viewport = [IntPtr]::Zero
$hostWin = [IntPtr]::Zero

# localizar ventana del host y viewport
Start-Sleep -Milliseconds 600
[void][W3]::EnumWindows([W3+EnumProc]{
    param($h,$l)
    if ([W3]::Pid($h) -eq $host0.Id -and [W3]::Cls($h) -eq 'GamingOverlayHostWindow') { $script:hostWin = $h }
    return $true
}, [IntPtr]::Zero)
if ($hostWin -ne [IntPtr]::Zero) {
    [void][W3]::EnumChildWindows($hostWin, [W3+EnumProc]{
        param($h,$l)
        if ([W3]::Cls($h) -eq 'GamingOverlayHostViewport') { $script:viewport = $h }
        return $true
    }, [IntPtr]::Zero)
}
"host hwnd=0x{0:X} viewport=0x{1:X}" -f $hostWin.ToInt64(), $viewport.ToInt64()

$cbHijo = [W3+EnumProc]{
    param($h,$l)
    $cl = [W3]::Cls($h)
    $key = ('0x{0:X8}' -f $h.ToInt64())
    $st = [W3]::St($h)
    $firma = "$cl|$st|$([W3]::Rect($h))|$([W3]::IsWindowVisible($h))"
    if (-not $estado.ContainsKey($key) -or $estado[$key] -ne $firma) {
        $estado[$key] = $firma
        $ms = [int]([DateTime]::Now - $t0).TotalMilliseconds
        $eventos.Add(("t={0,5} ms  hijo {1} {2,-26} vis={3,-5} {4,-22} style=0x{5:X8}{6}" -f `
            $ms, $key, $cl, [W3]::IsWindowVisible($h), [W3]::Rect($h), $st, [W3]::Dec($st)))
    }
    return $true
}

$captura = $false
$fin = $t0.AddMilliseconds($DuracionMs)
while ([DateTime]::Now -lt $fin) {
    $ms = [int]([DateTime]::Now - $t0).TotalMilliseconds
    if ($viewport -ne [IntPtr]::Zero) { [void][W3]::EnumChildWindows($viewport, $cbHijo, [IntPtr]::Zero) }
    if (-not $captura -and $ms -ge $CapturaEnMs) {
        $captura = $true
        try {
            [void][W3]::ShowWindow($hostWin, 5)
            [void][W3]::BringWindowToTop($hostWin)
            [void][W3]::SetForegroundWindow($hostWin)
            Start-Sleep -Milliseconds 700
            Add-Type -AssemblyName System.Drawing
            $r = [W3]::Rc($hostWin)
            $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
            $bmp = New-Object System.Drawing.Bitmap($w, $h)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
            $dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
            $png = Join-Path $dir ("captura-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".png")
            $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
            $g.Dispose(); $bmp.Dispose()
            "captura guardada: $png ($w x $h)"

            # seguna captura con el overlay oculto (Ctrl+F1 sintetico) para ver
            # la superficie del emulador descubierta
            [void][W3]::PostMessageW($hostWin, 0x0312, [IntPtr]0x4756, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 1500
            $r2 = [W3]::Rc($hostWin)
            $w2 = $r2.Right - $r2.Left; $h2 = $r2.Bottom - $r2.Top
            $bmp2 = New-Object System.Drawing.Bitmap($w2, $h2)
            $g2 = [System.Drawing.Graphics]::FromImage($bmp2)
            $g2.CopyFromScreen($r2.Left, $r2.Top, 0, 0, (New-Object System.Drawing.Size($w2, $h2)))
            $png2 = Join-Path $dir ("captura-sin-overlay-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".png")
            $bmp2.Save($png2, [System.Drawing.Imaging.ImageFormat]::Png)
            $g2.Dispose(); $bmp2.Dispose()
            "captura sin overlay: $png2 ($w2 x $h2)"
        } catch { "no se pudo capturar: " + $_.Exception.Message }
    }
    Start-Sleep -Milliseconds 200
}

$texto = ($eventos -join "`r`n")
$dirEv = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'
$texto | Set-Content -Path (Join-Path $dirEv ("hijos-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".txt")) -Encoding UTF8
$texto

"=== cerrando ==="
if ($hostWin -ne [IntPtr]::Zero) { [void][W3]::PostMessageW($hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero); Start-Sleep -Seconds 7 }
if (-not $host0.HasExited) { Stop-Process -Id $host0.Id -Force -ErrorAction SilentlyContinue }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
"cerrado"
