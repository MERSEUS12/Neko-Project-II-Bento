param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe',
    [int]$WaitSeconds = 8
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class WDiag {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int s);

    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

    static string Cls(IntPtr h) { var b = new StringBuilder(256); GetClassNameW(h, b, b.Capacity); return b.ToString(); }
    static string Txt(IntPtr h) { var b = new StringBuilder(256); GetWindowTextW(h, b, b.Capacity); return b.ToString(); }
    static string R(IntPtr h) { RECT r; GetWindowRect(h, out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right - r.Left, r.Bottom - r.Top); }
    static string C(IntPtr h) { RECT r; GetClientRect(h, out r); return String.Format("{0}x{1}", r.Right - r.Left, r.Bottom - r.Top); }
    static string Cloak(IntPtr h) { int v = 0; DwmGetWindowAttribute(h, 14, out v, 4); return v == 0 ? "CLOAKED" : "dwm-ok"; }

    public static List<string> Dump(uint pid) {
        var rows = new List<string>();
        EnumWindows(new EnumProc(delegate(IntPtr h, IntPtr p) {
            uint owner;
            GetWindowThreadProcessId(h, out owner);
            if (owner != pid) return true;
            rows.Add(String.Format("TOP  h=0x{0:X} vis={1} icon={2} {3} cli={4} cls={5} txt='{6}' style=0x{7:X8} ex=0x{8:X8} {9} parent=0x{10:X}",
                h.ToInt64(), IsWindowVisible(h), IsIconic(h), R(h), C(h), Cls(h), Txt(h),
                GetWindowLongPtr(h, -16).ToInt64(), GetWindowLongPtr(h, -20).ToInt64(), Cloak(h), GetParent(h).ToInt64()));
            EnumChildWindows(h, new EnumProc(delegate(IntPtr c, IntPtr p2) {
                rows.Add(String.Format("  CH h=0x{0:X} vis={1} {2} cli={3} cls={4} style=0x{5:X8}",
                    c.ToInt64(), IsWindowVisible(c), R(c), C(c), Cls(c), GetWindowLongPtr(c, -16).ToInt64()));
                return true;
            }), IntPtr.Zero);
            return true;
        }), IntPtr.Zero);
        return rows;
    }
}
"@

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Exe
$psi.WorkingDirectory = Split-Path $Exe
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)
"lanzado pid=$($proc.Id) en $(Get-Date -Format HH:mm:ss)"

Start-Sleep -Seconds $WaitSeconds

"--- ventanas a los ${WaitSeconds}s ---"
[WDiag]::Dump([uint32]$proc.Id)

$proc.Refresh()
"CPU=$([math]::Round($proc.TotalProcessorTime.TotalSeconds,2))s hilos=$($proc.Threads.Count) mem=$([math]::Round($proc.WorkingSet64/1MB,1))MB"

# captura del escritorio para ver si hay ventana negra o ninguna
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap 1920,1080
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen(0, 0, 0, 0, (New-Object System.Drawing.Size 1920,1080))
$out = Join-Path $env:TEMP 'np2-standalone.png'
$bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"captura: $out"

if (-not $proc.HasExited) {
    "cerrando..."
    try { $proc.CloseMainWindow() | Out-Null } catch {}
    Start-Sleep -Seconds 2
    if (-not $proc.HasExited) { $proc.Kill() }
}
"fin"
