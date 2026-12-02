param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\GamingOverlayHost.exe',
    [int]$DuracionMs = 12000,
    [int]$PasoMs = 200
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W2 {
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
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Txt(IntPtr h){ var b=new StringBuilder(256); GetWindowTextW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h, out r); return String.Format("({0},{1}) {2}x{3}", r.Left, r.Top, r.Right-r.Left, r.Bottom-r.Top); }
    public static long St(IntPtr h){ return GetWindowLongPtr(h,-16).ToInt64(); }
}
"@

$host0 = Start-Process -FilePath $Exe -PassThru
$t0 = [DateTime]::Now
$estado = @{}
$eventos = New-Object System.Collections.Generic.List[string]
$eventos.Add("=== muestreo $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') host pid=$($host0.Id) ===")

$cb = [W2+EnumProc]{
    param($h, $l)
    $pid2 = [W2]::Pid($h)
    if ($pid2 -ne 0 -and $pid2 -ne $PID) {
        $cl = [W2]::Cls($h)
        if ($cl -match '^(NP2|GamingOverlay|Chrome|IME|MSCTF)' ) {
            $vis = [W2]::IsWindowVisible($h)
            $st = [W2]::St($h)
            $pv = [W2]::GetParent($h)
            $key = ('0x{0:X8}' -f $h.ToInt64())
            $firma = "$pid2|$cl|$vis|$st|$pv|$([W2]::Rect($h))|$([W2]::Txt($h))"
            if (-not $estado.ContainsKey($key) -or $estado[$key] -ne $firma) {
                $estado[$key] = $firma
                $ms = [int]([DateTime]::Now - $t0).TotalMilliseconds
                $titulo = '"' + [W2]::Txt($h) + '"'
                $eventos.Add(("t={0,5} ms  {1}  pid={2,-6} {3,-26} padre=0x{4:X8} vis={5,-5} {6,-24} style=0x{7:X8} {8}" -f `
                    $ms, $key, $pid2, $cl, $pv.ToInt64(), $vis, [W2]::Rect($h), $st, $titulo))
            }
        }
    }
    return $true
}

$fin = $t0.AddMilliseconds($DuracionMs)
while ([DateTime]::Now -lt $fin) {
    [void][W2]::EnumWindows($cb, [IntPtr]::Zero)
    Start-Sleep -Milliseconds $PasoMs
}

$texto = ($eventos -join "`r`n")
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$texto | Set-Content -Path (Join-Path $dir ("muestreo-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".txt")) -Encoding UTF8
$texto

"=== cerrando ==="
$hostWin = 0
[void][W2]::EnumWindows([W2+EnumProc]{ param($h,$l) if([W2]::Pid($h) -eq $host0.Id -and [W2]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:hostWin = $h }; return $true }, [IntPtr]::Zero)
if ($hostWin -ne 0) { [void][W2]::PostMessageW($hostWin, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero); Start-Sleep -Seconds 7 }
if (-not $host0.HasExited) { Stop-Process -Id $host0.Id -Force -ErrorAction SilentlyContinue }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
"cerrado"
