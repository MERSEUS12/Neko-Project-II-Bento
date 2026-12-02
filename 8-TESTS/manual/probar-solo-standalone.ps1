param(
    [string]$Dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local'
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class WN {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int idx);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h, out r); return String.Format("({0},{1})-({2},{3}) {4}x{5}", r.Left, r.Top, r.Right, r.Bottom, r.Right-r.Left, r.Bottom-r.Top); }
    public static long St(IntPtr h){ return GetWindowLongPtr(h,-16).ToInt64(); }
}
"@

$proc = Start-Process -FilePath (Join-Path $Dir 'NP21kai_windows.exe') -WorkingDirectory $Dir -PassThru
$script:emu = [IntPtr]::Zero
$t0 = [DateTime]::Now
while (($script:emu -eq [IntPtr]::Zero) -and (([DateTime]::Now - $t0).TotalMilliseconds -lt 15000)) {
    [void][WN]::EnumWindows([WN+EnumProc]{ param($h,$l) if([WN]::Pid($h) -eq $proc.Id -and [WN]::Cls($h) -eq 'NP2-MainWindow'){ $script:emu = $h }; return $true }, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 25
}
Start-Sleep -Seconds 5
"independiente: rect=$([WN]::Rect($script:emu)) style=0x$('{0:X8}' -f [WN]::St($script:emu))"

[void][WN]::PostMessageW($script:emu, 0x0111, [IntPtr]40502, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"fullscreen:    rect=$([WN]::Rect($script:emu)) style=0x$('{0:X8}' -f [WN]::St($script:emu))"

[void][WN]::PostMessageW($script:emu, 0x0111, [IntPtr]40501, [IntPtr]::Zero)
Start-Sleep -Seconds 3
"vuelta:        rect=$([WN]::Rect($script:emu)) style=0x$('{0:X8}' -f [WN]::St($script:emu))"

[void][WN]::PostMessageW($script:emu, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
$t1 = [DateTime]::Now
while (-not $proc.HasExited -and ([DateTime]::Now - $t1).TotalMilliseconds -lt 10000) { Start-Sleep -Milliseconds 50 }
"cerrado=$($proc.HasExited) en $([int]([DateTime]::Now - $t1).TotalMilliseconds) ms"
if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
"fin"
