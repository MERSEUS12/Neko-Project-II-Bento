$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class Geo {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static IntPtr FindHost(uint pid) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(new EnumProc(delegate(IntPtr h, IntPtr p) {
            uint owner; GetWindowThreadProcessId(h, out owner);
            var b = new StringBuilder(128); GetClassNameW(h, b, b.Capacity);
            if (owner == pid && b.ToString() == "GamingOverlayHostWindow") { found = h; return false; }
            return true;
        }), IntPtr.Zero);
        return found;
    }
    public static string Dump(IntPtr h, string label, IntPtr origin) {
        RECT w, c;
        GetWindowRect(h, out w);
        GetClientRect(h, out c);
        var cls = new StringBuilder(128); GetClassNameW(h, cls, cls.Capacity);
        int relX = 0, relY = 0;
        if (origin != IntPtr.Zero) {
            RECT or; GetWindowRect(origin, out or);
            relX = w.Left - or.Left; relY = w.Top - or.Top;
        }
        return string.Format("{0}: class={1} rect=({2},{3})-({4},{5}) {6}x{7} client={8}x{9} rel=({10},{11}) parent={12}",
            label, cls, w.Left, w.Top, w.Right, w.Bottom, w.Right-w.Left, w.Bottom-w.Top,
            c.Right-c.Left, c.Bottom-c.Top, relX, relY, GetParent(h));
    }
}
"@
$exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $exe; $psi.WorkingDirectory = Split-Path $exe; $psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)
"pid=$($proc.Id)"
$hostHwnd = [IntPtr]::Zero
for ($i = 0; $i -lt 40 -and $hostHwnd -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 400
    $hostHwnd = [Geo]::FindHost([uint32]$proc.Id)
}
if ($hostHwnd -eq [IntPtr]::Zero) { throw 'sin ventana' }
Start-Sleep -Seconds 8
[Geo]::Dump($hostHwnd, 'HOST', [IntPtr]::Zero)
[Geo]::EnumChildWindows($hostHwnd, { param($h, $p) [Geo]::Dump($h, '  HIJO', $hostHwnd) | Out-Host; return $true }, [IntPtr]::Zero)
"--- log ---"
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 14
try { $proc.CloseMainWindow() | Out-Null } catch {}
Start-Sleep -Seconds 2
if (-not $proc.HasExited) { $proc.Kill() }
Get-Process NP21kai_windows -ErrorAction SilentlyContinue | ForEach-Object { $_.Kill() }
