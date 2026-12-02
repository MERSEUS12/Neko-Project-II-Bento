param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\GamingOverlayHost.exe',
    [int]$MsAntesDeCerrar = 6000
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W7 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Txt(IntPtr h){ var b=new StringBuilder(256); GetWindowTextW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h,out r); return String.Format("({0},{1}) {2}x{3}", r.Left, r.Top, r.Right-r.Left, r.Bottom-r.Top); }
    public static long St(IntPtr h){ return GetWindowLongPtr(h,-16).ToInt64(); }
}
"@

$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$log = New-Object System.Collections.Generic.List[string]
$vistos = @{}

$proc = Start-Process -FilePath $Exe -PassThru
$t0 = [DateTime]::Now

# Sondeo de alta frecuencia: cualquier ventana visible de cualquiera de los dos
# procesos, con su primer instante de aparicion.
$finArranque = $t0.AddMilliseconds($MsAntesDeCerrar)
while ([DateTime]::Now -lt $finArranque) {
    $ms = [int]([DateTime]::Now - $t0).TotalMilliseconds
    $cb = [W7+EnumProc]{
        param($h,$l)
        $pid_ = [W7]::Pid($h)
        if ($pid_ -eq $proc.Id -or (Get-Process -Id $pid_ -ErrorAction SilentlyContinue).ProcessName -eq 'NP21kai_windows') {
            $cl = [W7]::Cls($h)
            if ($cl -eq 'GamingOverlayHostViewport') { return $true }
            $vis = [W7]::IsWindowVisible($h)
            $key = ('0x{0:X8}' -f $h.ToInt64())
            $firma = "$pid_|$cl|$([W7]::Rect($h))|$vis|$([W7]::St($h))"
            if (-not $vistos.ContainsKey($key) -or $vistos[$key] -ne $firma) {
                $vistos[$key] = $firma
                $log.Add(("t={0,5} ms  pid={1} {2} {3,-28} vis={4,-5} {5,-24} style=0x{6:X8} txt='{7}'" -f `
                    $ms, $pid_, $key, $cl, $vis, [W7]::Rect($h), [W7]::St($h), [W7]::Txt($h)))
            }
        }
        return $true
    }
    [void][W7]::EnumWindows($cb, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 50
}

# Cierre: se manda WM_CLOSE y se vigila que no quede nada visible.
$hostWin = [IntPtr]::Zero
[void][W7]::EnumWindows([W7+EnumProc]{ param($h,$l) if([W7]::Pid($h) -eq $proc.Id -and [W7]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
$log.Add("--- WM_CLOSE a host 0x{0:X} ---" -f $hostWin.ToInt64())

$tCierre = [DateTime]::Now
[void][W7]::PostMessageW($hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
$finCierre = $tCierre.AddSeconds(8)
while ([DateTime]::Now -lt $finCierre) {
    $ms = [int]([DateTime]::Now - $tCierre).TotalMilliseconds
    $panorama = New-Object System.Collections.Generic.List[string]
    [void][W7]::EnumWindows([W7+EnumProc]{
        param($h,$l)
        $pid_ = [W7]::Pid($h)
        $pname = (Get-Process -Id $pid_ -ErrorAction SilentlyContinue).ProcessName
        if (($pid_ -eq $proc.Id -or $pname -eq 'NP21kai_windows') -and [W7]::IsWindowVisible($h)) {
            $script:panorama.Add(("{0} pid={1} {2} {3}" -f (('0x{0:X8}' -f $h.ToInt64())), $pid_, [W7]::Cls($h), [W7]::Rect($h)))
        }
        return $true
    }, [IntPtr]::Zero)
    $estado = if ($panorama.Count -eq 0) { 'sin ventanas visibles' } else { $panorama -join ' | ' }
    if ($estado -ne $script:ultimo) {
        $log.Add(("cierre t={0,5} ms  {1}" -f $ms, $estado))
        $script:ultimo = $estado
    }
    Start-Sleep -Milliseconds 50
}

foreach ($p in @($proc.Id) + @(Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)) {
    $pp = Get-Process -Id $p -ErrorAction SilentlyContinue
    if ($pp) { $log.Add("proceso vivo todavia: $($pp.ProcessName) pid=$p") }
}

$archivo = Join-Path $dir ("arranque-cierre-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".txt")
$log | Set-Content -Path $archivo -Encoding UTF8
"guardado: $archivo"
$log

if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
