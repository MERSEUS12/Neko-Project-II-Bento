param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\GamingOverlayHost.exe',
    [int]$Espera = 8,
    [switch]$Cerrar
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;

public class Win {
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
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    public static string Dump(IntPtr h) {
        uint pid;
        GetWindowThreadProcessId(h, out pid);
        var cls = new StringBuilder(256);
        GetClassNameW(h, cls, cls.Capacity);
        var txt = new StringBuilder(256);
        GetWindowTextW(h, txt, txt.Capacity);
        RECT r;
        GetWindowRect(h, out r);
        long style = GetWindowLongPtr(h, -16).ToInt64();
        long ex = GetWindowLongPtr(h, -20).ToInt64();
        IntPtr parent = GetParent(h);
        return String.Format(
            "hwnd=0x{0:X8} pid={1,-6} clase={2,-28} padre=0x{3:X8} visible={4,-5} rect=({5},{6})-({7},{8}) {9}x{10} style=0x{11:X8}{12} exstyle=0x{13:X8} titulo=\"{14}\"",
            h.ToInt64() & 0xFFFFFFFF, pid, cls.ToString(), parent.ToInt64() & 0xFFFFFFFF,
            IsWindowVisible(h), r.Left, r.Top, r.Right, r.Bottom,
            r.Right - r.Left, r.Bottom - r.Top,
            style, DecodeStyle(style), ex, txt.ToString());
    }

    public static string DecodeStyle(long s) {
        var b = new StringBuilder();
        Action<long,string> add = (bit, name) => { if ((s & bit) != 0) b.Append(" " + name); };
        add(0x80000000L, "WS_POPUP");
        add(0x40000000L, "WS_CHILD");
        add(0x20000000L, "WS_MINIMIZE");
        add(0x10000000L, "WS_VISIBLE");
        add(0x08000000L, "WS_DISABLED");
        add(0x04000000L, "WS_CLIPSIBLINGS");
        add(0x02000000L, "WS_CLIPCHILDREN");
        add(0x01000000L, "WS_MAXIMIZE");
        add(0x00C00000L, "WS_CAPTION");
        add(0x00800000L, "WS_BORDER");
        add(0x00400000L, "WS_DLGFRAME");
        add(0x00200000L, "WS_VSCROLL");
        add(0x00100000L, "WS_HSCROLL");
        add(0x00080000L, "WS_SYSMENU");
        add(0x00040000L, "WS_THICKFRAME");
        add(0x00020000L, "WS_MINIMIZEBOX");
        add(0x00010000L, "WS_MAXIMIZEBOX");
        return b.ToString();
    }
}
"@

$host0 = Start-Process -FilePath $Exe -PassThru
"host lanzado: pid=$($host0.Id) exe=$Exe"
Start-Sleep -Seconds $Espera

$pids = @($host0.Id)
$emu = Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue
if ($emu) { $pids += ($emu | ForEach-Object { $_.Id }) }
"pids implicados: $($pids -join ', ')"

$lineas = New-Object System.Collections.Generic.List[string]
$lineas.Add("=== volcado $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===")
$lineas.Add("host pid=$($host0.Id)  emulador pid=$($emu.Id -join ',')")
$lineas.Add("")

$cb = [Win+EnumProc]{
    param($h, $l)
    $pid2 = 0
    [void][Win]::GetWindowThreadProcessId($h, [ref]$pid2)
    if ($pids -contains [int]$pid2) {
        $lineas.Add("TOP  " + [Win]::Dump($h))
    }
    return $true
}
[void][Win]::EnumWindows($cb, [IntPtr]::Zero)

# hijos de cada ventana de los procesos implicados
$tops = @()
$cb2 = [Win+EnumProc]{
    param($h, $l)
    $pid2 = 0
    [void][Win]::GetWindowThreadProcessId($h, [ref]$pid2)
    if ($pids -contains [int]$pid2) { $script:tops += $h }
    return $true
}
[void][Win]::EnumWindows($cb2, [IntPtr]::Zero)

$cb3 = [Win+EnumProc]{
    param($h, $l)
    $pid2 = 0
    [void][Win]::GetWindowThreadProcessId($h, [ref]$pid2)
    if ($pids -contains [int]$pid2) {
        $lineas.Add("HIJO " + [Win]::Dump($h))
    }
    return $true
}
foreach ($t in $tops) { [void][Win]::EnumChildWindows($t, $cb3, [IntPtr]::Zero) }

$texto = ($lineas -join "`r`n")
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\evidencia'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$salida = Join-Path $dir ("ventanas-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".txt")
$texto | Set-Content -Path $salida -Encoding UTF8
$texto

if ($Cerrar) {
    "=== cerrando host ==="
    [void][Win]::PostMessageW($host0.MainWindowHandle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
    Start-Sleep -Seconds 6
    if (-not $host0.HasExited) {
        "el host sigue vivo; terminando"
        Stop-Process -Id $host0.Id -Force -ErrorAction SilentlyContinue
        Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
}
