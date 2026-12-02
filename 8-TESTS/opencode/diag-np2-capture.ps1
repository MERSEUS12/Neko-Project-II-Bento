param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe'
)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class WCap {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int s);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h) { var b = new StringBuilder(256); GetClassNameW(h, b, b.Capacity); return b.ToString(); }
    public static IntPtr FindMain(uint pid) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(new EnumProc(delegate(IntPtr h, IntPtr p) {
            uint owner; GetWindowThreadProcessId(h, out owner);
            if (owner == pid && Cls(h) == "NP2-MainWindow") { found = h; return false; }
            return true;
        }), IntPtr.Zero);
        return found;
    }
}
"@

Add-Type -AssemblyName System.Drawing

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Exe
$psi.WorkingDirectory = Split-Path $Exe
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)
"pid=$($proc.Id)"

$hwnd = [IntPtr]::Zero
for ($i = 0; $i -lt 30 -and $hwnd -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 400
    $hwnd = [WCap]::FindMain([uint32]$proc.Id)
}
if ($hwnd -eq [IntPtr]::Zero) { throw "sin ventana NP2-MainWindow" }
Start-Sleep -Seconds 5

$r = New-Object WCap+RECT
[void][WCap]::GetWindowRect($hwnd, [ref]$r)
"hwnd=0x{0:X} rect=({1},{2})-({3},{4}) {5}x{6}" -f $hwnd.ToInt64(), $r.Left, $r.Top, $r.Right, $r.Bottom, ($r.Right - $r.Left), ($r.Bottom - $r.Top)
"foreground=0x{0:X}  esNP2={1}" -f [WCap]::GetForegroundWindow().ToInt64(), ([WCap]::GetForegroundWindow() -eq $hwnd)
$prev = [WCap]::GetWindow($hwnd, 3)   # GW_HWNDPREV (encima en z-order)
"ventana encima = 0x{0:X} cls={1}" -f $prev.ToInt64(), [WCap]::Cls($prev)
$cloak = 0
[void][WCap]::DwmGetWindowAttribute($hwnd, 14, [ref]$cloak, 4)
"dwm cloaked flags=$cloak"

# contenido de la ventana aunque este tapada
$w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
$bmp = New-Object System.Drawing.Bitmap $w, $h
$g = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $g.GetHdc()
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class PW {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
}
"@
$ok = [PW]::PrintWindow($hwnd, $hdc, 2)
$g.ReleaseHdc($hdc); $g.Dispose()
$out1 = Join-Path $env:TEMP 'np2-printwindow.png'
$bmp.Save($out1, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
"PrintWindow ok=$ok -> $out1"

# traer al frente y capturar del escritorio
[void][WCap]::ShowWindow($hwnd, 9)   # SW_RESTORE
[void][WCap]::BringWindowToTop($hwnd)
[void][WCap]::SetForegroundWindow($hwnd)
Start-Sleep -Seconds 2
$bmp2 = New-Object System.Drawing.Bitmap $w, $h
$g2 = [System.Drawing.Graphics]::FromImage($bmp2)
$g2.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size $w, $h))
$out2 = Join-Path $env:TEMP 'np2-al-frente.png'
$bmp2.Save($out2, [System.Drawing.Imaging.ImageFormat]::Png); $g2.Dispose(); $bmp2.Dispose()
"tras traer al frente -> $out2"

if (-not $proc.HasExited) { try { $proc.CloseMainWindow() | Out-Null } catch {}; Start-Sleep -Seconds 2; if (-not $proc.HasExited) { $proc.Kill() } }
"fin"
