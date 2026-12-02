param([string]$Out = "$env:TEMP\sp-captura.png")
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class Cap {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static IntPtr Find(uint pid) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(new EnumProc(delegate(IntPtr h, IntPtr p) {
            uint owner; GetWindowThreadProcessId(h, out owner);
            var b = new StringBuilder(128); GetClassNameW(h, b, b.Capacity);
            if (owner == pid && b.ToString() == "GamingOverlayHostWindow") { found = h; return false; }
            return true;
        }), IntPtr.Zero);
        return found;
    }
}
"@
Add-Type -AssemblyName System.Drawing
$pidHost = [uint32](Get-Content "$env:TEMP\sp-host-pid.txt").Trim()
$hwnd = [Cap]::Find($pidHost)
if ($hwnd -eq [IntPtr]::Zero) { throw "ventana no encontrada" }
[void][Cap]::ShowWindow($hwnd, 9)
[void][Cap]::SetWindowPos($hwnd, [IntPtr](-1), 0, 0, 0, 0, 0x0001 -bor 0x0002)
[void][Cap]::SetForegroundWindow($hwnd)
Start-Sleep -Milliseconds 800
$r = New-Object Cap+RECT
[void][Cap]::GetWindowRect($hwnd, [ref]$r)
[void][Cap]::SetWindowPos($hwnd, [IntPtr](-2), 0, 0, 0, 0, 0x0001 -bor 0x0002)
$w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
$bmp = New-Object System.Drawing.Bitmap $w, $h
$g = [System.Drawing.Graphics]::FromImage($bmp)
Start-Sleep -Milliseconds 500
$g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size $w, $h))
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"captura=$Out ${w}x${h} en ($($r.Left),$($r.Top))"
Get-Process -Id $pidHost -ErrorAction SilentlyContinue | Select-Object Id,Responding,@{n='cpu';e={[math]::Round($_.TotalProcessorTime.TotalSeconds,2)}} | Format-Table -AutoSize
Get-Content "$env:LOCALAPPDATA\GamingOverlayHost\host.log" -Tail 4
