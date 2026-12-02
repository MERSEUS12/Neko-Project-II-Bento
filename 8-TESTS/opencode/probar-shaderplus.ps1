param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe'
)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class WinClick2 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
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
    public static bool ForceFront(IntPtr h) {
        ShowWindow(h, 6);            // SW_MINIMIZE
        System.Threading.Thread.Sleep(350);
        ShowWindow(h, 9);            // SW_RESTORE
        System.Threading.Thread.Sleep(350);
        BringWindowToTop(h);
        SetWindowPos(h, (IntPtr)(-1), 0, 0, 0, 0, 0x0001 | 0x0002); // TOPMOST, NOSIZE|NOMOVE
        SetWindowPos(h, (IntPtr)(-2), 0, 0, 0, 0, 0x0001 | 0x0002); // NOTOPMOST
        keybd_event(0x12, 0, 0, UIntPtr.Zero);
        keybd_event(0x12, 0, 2, UIntPtr.Zero);
        SetForegroundWindow(h);
        System.Threading.Thread.Sleep(500);
        return GetForegroundWindow() == h;
    }
    public static void Click(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(150);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(70);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(180);
    }
}
"@

Add-Type -AssemblyName System.Drawing
$logPath = "$env:LOCALAPPDATA\GamingOverlayHost\host.log"
$before = @(Get-Content $logPath -ErrorAction SilentlyContinue).Count
if (-not $before) { $before = 0 }

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Exe
$psi.WorkingDirectory = Split-Path $Exe
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)
"host pid=$($proc.Id)"

$hwnd = [IntPtr]::Zero
for ($i = 0; $i -lt 40 -and $hwnd -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 400
    $hwnd = [WinClick2]::Find([uint32]$proc.Id)
}
if ($hwnd -eq [IntPtr]::Zero) { throw "sin ventana host" }
Start-Sleep -Seconds 7
$front = [WinClick2]::ForceFront($hwnd)
"al frente=$front  foreground=0x{0:X}" -f [WinClick2]::GetForegroundWindow().ToInt64()
Start-Sleep -Milliseconds 600

$r = New-Object WinClick2+RECT
[void][WinClick2]::GetWindowRect($hwnd, [ref]$r)
$w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
"ventana=($($r.Left),$($r.Top)) ${w}x${h}"

function Shot([string]$name) {
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size $w, $h))
    $out = Join-Path $env:TEMP ($name + '.png')
    $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    "captura: $out"
}
function ShowLog {
    Get-Content $logPath | Select-Object -Skip $script:before | Select-String -Pattern 'Shader Plus|Ajustes CRT' | ForEach-Object { $_.Line }
}

Shot 'sp-0-inicio'

# Panel derecho de 303 px. Coordenadas tomadas de la captura del contenedor.
$tabShader = @($r.Left + 450, $r.Top + 100)
$tabMain   = @($r.Left + 385, $r.Top + 100)
$cardBest  = @($r.Left + 410, $r.Top + 190)
$cardRetro = @($r.Left + 520, $r.Top + 190)
$switchCrt = @($r.Left + 595, $r.Top + 147)

"clic pestaña Shader Plus en $($tabShader[0]),$($tabShader[1])"
[WinClick2]::Click($tabShader[0], $tabShader[1])
Start-Sleep -Seconds 1
Shot 'sp-1-pestana'

"clic Best Dithering en $($cardBest[0]),$($cardBest[1])"
[WinClick2]::Click($cardBest[0], $cardBest[1])
Start-Sleep -Seconds 1
Shot 'sp-2-best'
"--- log tras Best ---"
ShowLog

"clic Retro TV en $($cardRetro[0]),$($cardRetro[1])"
[WinClick2]::Click($cardRetro[0], $cardRetro[1])
Start-Sleep -Seconds 1
Shot 'sp-3-retro'
"--- log tras Retro ---"
ShowLog

"clic pestaña Principal en $($tabMain[0]),$($tabMain[1])"
[WinClick2]::Click($tabMain[0], $tabMain[1])
Start-Sleep -Seconds 1
Shot 'sp-4-principal'

"clic interruptor CRT en $($switchCrt[0]),$($switchCrt[1])"
[WinClick2]::Click($switchCrt[0], $switchCrt[1])
Start-Sleep -Seconds 1
Shot 'sp-5-crt-on'
"--- log tras activar CRT ---"
ShowLog

try { if (-not $proc.HasExited) { $proc.CloseMainWindow() | Out-Null } } catch {}
Start-Sleep -Seconds 2
if (-not $proc.HasExited) { $proc.Kill() }
Get-Process NP21kai_windows -ErrorAction SilentlyContinue | ForEach-Object { $_.Kill() }
"fin"
