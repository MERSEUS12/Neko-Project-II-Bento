$ErrorActionPreference = 'Continue'
$dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local'
$slot0 = Join-Path $dir 'NP21kai_windows.S00'
if (Test-Path $slot0) { Remove-Item $slot0 -Force }

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class Np2Cmd {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern uint SendMessageTimeoutW(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] public static extern IntPtr FindWindowW(string cls, string title);
    public static string Describe(IntPtr h) {
        uint pid; GetWindowThreadProcessId(h, out pid);
        var cls = new StringBuilder(128); GetClassNameW(h, cls, cls.Capacity);
        return string.Format("hwnd=0x{0:X} pid={1} class={2} parent=0x{3:X} visible={4}",
            h.ToInt64(), pid, cls, GetParent(h).ToInt64(), IsWindowVisible(h));
    }
    public static string FindMain(uint wantPid) {
        IntPtr found = IntPtr.Zero;
        // La ventana principal de NP2kai es WS_CHILD del viewport del contenedor,
        // así que hay que recorrer ventanas hija, no las de primer nivel.
        EnumWindows(new EnumProc(delegate(IntPtr top, IntPtr p) {
            EnumChildWindows(top, new EnumProc(delegate(IntPtr h, IntPtr q) {
                uint pid; GetWindowThreadProcessId(h, out pid);
                if (pid != wantPid) return true;
                var cls = new StringBuilder(128); GetClassNameW(h, cls, cls.Capacity);
                if (cls.ToString() == "NP2-MainWindow") { found = h; return false; }
                return true;
            }), IntPtr.Zero);
            return found == IntPtr.Zero;
        }), IntPtr.Zero);
        return found == IntPtr.Zero ? "" : Describe(found);
    }
    public static string ListChildren(uint wantPid) {
        var sb = new StringBuilder();
        EnumWindows(new EnumProc(delegate(IntPtr top, IntPtr p) {
            EnumChildWindows(top, new EnumProc(delegate(IntPtr h, IntPtr q) {
                uint pid; GetWindowThreadProcessId(h, out pid);
                if (pid != wantPid) return true;
                var cls = new StringBuilder(128); GetClassNameW(h, cls, cls.Capacity);
                sb.AppendLine("    " + Describe(h));
                return true;
            }), IntPtr.Zero);
            return true;
        }), IntPtr.Zero);
        return sb.ToString();
    }
    public static string Send(IntPtr h, uint cmd, out IntPtr res) {
        uint r = SendMessageTimeoutW(h, 0x0111, (IntPtr)cmd, IntPtr.Zero, 0x0002, 3000, out res);
        return string.Format("ok={0} result=0x{1:X}", r, res.ToInt64());
    }
}
"@

$proc = Start-Process -FilePath (Join-Path $dir 'GamingOverlayHost.exe') -WorkingDirectory $dir -PassThru
Start-Sleep -Seconds 9
$np2 = Get-Process NP21kai_windows -ErrorAction SilentlyContinue
if (-not $np2) { "NO HAY NP2"; exit 1 }
"np2 pid=$($np2.Id)"

$desc = [Np2Cmd]::FindMain([uint32]$np2.Id)
"ventana principal: $desc"
"ventanas hijas de NP2:"
[Np2Cmd]::ListChildren([uint32]$np2.Id)

if (-not $desc) { "no se encontro NP2-MainWindow"; $proc.Kill(); exit 1 }
$hwnd = [IntPtr]([Convert]::ToInt64(($desc -split 'hwnd=0x')[1].Split(' ')[0], 16))
"enviando WM_COMMAND 40201 a $([Np2Cmd]::Describe($hwnd))"
$res = [IntPtr]::Zero
$r = [Np2Cmd]::Send($hwnd, 40201, [ref]$res)
"envio: $r"
Start-Sleep -Seconds 2
if (Test-Path $slot0) { "S00 OK: $((Get-Item $slot0).Length) B" } else { "S00 NO EXISTE" }
Get-ChildItem $dir -Filter '*.S0*' | ForEach-Object { "  $($_.Name) $($_.Length) B" }

$proc.Kill()
Start-Sleep -Seconds 1
try { Stop-Process -Name NP21kai_windows -Force -ErrorAction SilentlyContinue } catch {}
"fin"
