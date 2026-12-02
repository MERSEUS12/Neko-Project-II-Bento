param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe',
    [int]$WaitSeconds = 14
)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class WHost {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern int GetWindowTextLengthW(IntPtr h);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

    public static string Cls(IntPtr h) { var b = new StringBuilder(256); GetClassNameW(h, b, b.Capacity); return b.ToString(); }
    public static string Txt(IntPtr h) { var b = new StringBuilder(512); GetWindowTextW(h, b, b.Capacity); return b.ToString(); }
    public static string R(IntPtr h) { RECT r; GetWindowRect(h, out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right - r.Left, r.Bottom - r.Top); }
    public static string C(IntPtr h) { RECT r; GetClientRect(h, out r); return String.Format("{0}x{1}", r.Right - r.Left, r.Bottom - r.Top); }

    public static List<string> Dump(uint pid) {
        var rows = new List<string>();
        EnumWindows(new EnumProc(delegate(IntPtr h, IntPtr p) {
            uint owner; GetWindowThreadProcessId(h, out owner);
            if (owner != pid) return true;
            rows.Add(String.Format("TOP h=0x{0:X} vis={1} enab={2} hung={3} {4} cli={5} cls={6} txt='{7}'",
                h.ToInt64(), IsWindowVisible(h), IsWindowEnabled(h), IsHungAppWindow(h), R(h), C(h), Cls(h), Txt(h)));
            EnumChildWindows(h, new EnumProc(delegate(IntPtr c, IntPtr p2) {
                uint owner2; GetWindowThreadProcessId(c, out owner2);
                rows.Add(String.Format("  CH h=0x{0:X} pid={1} vis={2} {3} cli={4} cls={5} txt='{6}'",
                    c.ToInt64(), owner2, IsWindowVisible(c), R(c), C(c), Cls(c), Txt(c)));
                return true;
            }), IntPtr.Zero);
            return true;
        }), IntPtr.Zero);
        return rows;
    }
}
"@

$before = @(Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -ErrorAction SilentlyContinue).Count
if (-not $before) { $before = 0 }

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Exe
$psi.WorkingDirectory = Split-Path $Exe
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)
"host pid=$($proc.Id) lanzado $(Get-Date -Format HH:mm:ss)"

Start-Sleep -Seconds 3
$proc.Refresh()
"t=3s cpu=$([math]::Round($proc.TotalProcessorTime.TotalSeconds,2))s respond=$($proc.Responding)"
Start-Sleep -Seconds ($WaitSeconds - 3)
$proc.Refresh()
"t=${WaitSeconds}s cpu=$([math]::Round($proc.TotalProcessorTime.TotalSeconds,2))s respond=$($proc.Responding)"

[WHost]::Dump([uint32]$proc.Id)

Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap 1920,1080
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen(0, 0, 0, 0, (New-Object System.Drawing.Size 1920,1080))
$out = Join-Path $env:TEMP 'host-atascado.png'
$bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"captura: $out"

"--- log nuevo ---"
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" | Select-Object -Skip $before | Select-Object -Last 30

# cerrar con WM_CLOSE al host; si no responde, matar
$hostWin = [IntPtr]::Zero
[void][WHost]::EnumWindows([WHost+EnumProc]{ param($h,$l) $o=0; [void][WHost]::GetWindowThreadProcessId($h,[ref]$o); if($o -eq $proc.Id -and [WHost]::Cls($h) -eq 'GamingOverlayHostViewport'){ return $true }; return $true },[IntPtr]::Zero)
if (-not $proc.HasExited) {
    try { $proc.CloseMainWindow() | Out-Null } catch {}
    Start-Sleep -Seconds 3
    if (-not $proc.HasExited) { "no cerró; terminando"; $proc.Kill() }
}
Get-Process NP21kai_windows -ErrorAction SilentlyContinue | ForEach-Object { "np2 suelto pid=$($_.Id); terminando"; $_.Kill() }
"fin"
