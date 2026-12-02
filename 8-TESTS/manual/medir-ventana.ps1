param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe'
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class GP {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
}
"@
$script:ventanaHost = [IntPtr]::Zero
$p = Start-Process -FilePath $Exe -PassThru
$t0 = [DateTime]::Now
while (($script:ventanaHost -eq [IntPtr]::Zero) -and (([DateTime]::Now - $t0).TotalMilliseconds -lt 15000)) {
    [void][GP]::EnumWindows([GP+EnumProc]{ param($h,$l) if([GP]::Pid($h) -eq $p.Id -and [GP]::Cls($h) -eq 'GamingOverlayHostWindow'){ $script:ventanaHost = $h }; return $true }, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 25
}
Start-Sleep -Seconds 6
$w = New-Object GP+RECT; [void][GP]::GetWindowRect($script:ventanaHost, [ref]$w)
$c = New-Object GP+RECT; [void][GP]::GetClientRect($script:ventanaHost, [ref]$c)
$o = New-Object GP+POINT; [void][GP]::ClientToScreen($script:ventanaHost, [ref]$o)
"ventana:  $($w.Right-$w.Left) x $($w.Bottom-$w.Top)  en ($($w.Left),$($w.Top))"
"cliente:  $($c.Right-$c.Left) x $($c.Bottom-$c.Top)  origen pantalla ($($o.X),$($o.Y))"
"no-cliente: ancho $((($w.Right-$w.Left)-($c.Right-$c.Left)))  alto $((($w.Bottom-$w.Top)-($c.Bottom-$c.Top)))"
"=== hijos del host ==="
$script:hijos = New-Object System.Collections.ArrayList
[void][GP]::EnumChildWindows($script:ventanaHost, [GP+EnumProc]{
    param($h,$l)
    $r = New-Object GP+RECT; [void][GP]::GetWindowRect($h, [ref]$r)
    $cr = New-Object GP+RECT; [void][GP]::GetClientRect($h, [ref]$cr)
    [void]$script:hijos.Add(("  {0,-32} pos=({1},{2}) tam={3}x{4} cliente={5}x{6}" -f [GP]::Cls($h), $r.Left, $r.Top, ($r.Right-$r.Left), ($r.Bottom-$r.Top), ($cr.Right-$cr.Left), ($cr.Bottom-$cr.Top)))
    return $true
}, [IntPtr]::Zero)
$script:hijos | ForEach-Object { $_ }
[void][GP]::PostMessageW($script:ventanaHost, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 2
if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force

