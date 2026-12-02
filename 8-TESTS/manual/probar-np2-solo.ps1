param(
    [string]$Emu = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\NP21kai_windows.exe',
    [int]$ParentW = 1920,
    [int]$ParentH = 1080
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W5 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll", EntryPoint="CreateWindowExW", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern IntPtr CreateWindowEx(uint ex, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
    [DllImport("user32.dll")] public static extern bool DestroyWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool UpdateWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Txt(IntPtr h){ var b=new StringBuilder(256); GetWindowTextW(h,b,b.Capacity); return b.ToString(); }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h,out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
    public static string Cli(IntPtr h){ RECT r; GetClientRect(h,out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
    public static long St(IntPtr h){ return GetWindowLongPtr(h,-16).ToInt64(); }
    public static string Dec(long s){
        var b=new StringBuilder();
        if((s&0x40000000L)!=0)b.Append(" CHILD");
        if((s&0x10000000L)!=0)b.Append(" VISIBLE");
        if((s&0x00C00000L)!=0)b.Append(" CAPTION");
        if((s&0x00080000L)!=0)b.Append(" SYSMENU");
        if((s&0x00040000L)!=0)b.Append(" THICKFRAME");
        if((s&0x80000000L)!=0)b.Append(" POPUP");
        return b.ToString();
    }
}
"@

$parent = [W5]::CreateWindowEx(0, "STATIC", "NP2 parent test", 0x10CF0000, 0, 0, $ParentW, $ParentH, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
if ($parent -eq [IntPtr]::Zero) { throw "no se pudo crear la ventana padre" }
[void][W5]::ShowWindow($parent, 1)
[void][W5]::UpdateWindow($parent)
"padre=0x{0:X} {1}" -f $parent.ToInt64(), [W5]::Rect($parent)

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Emu
$psi.Arguments = "/parenthwnd:$($parent.ToInt64())"
$psi.WorkingDirectory = Split-Path $Emu
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)
"emulador pid=$($proc.Id)"

$child = [IntPtr]::Zero
for ($i = 0; $i -lt 40 -and $child -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 400
    [void][W5]::EnumChildWindows($parent, [W5+EnumProc]{ param($h,$l) if([W5]::Cls($h) -eq 'NP2-MainWindow'){ $script:child = $h }; return $true }, [IntPtr]::Zero)
}
if ($child -eq [IntPtr]::Zero) { throw "sin ventana hija" }
"hija=0x{0:X} {1} style=0x{2:X8}{3}" -f $child.ToInt64(), [W5]::Rect($child), [W5]::St($child), [W5]::Dec([W5]::St($child))

Start-Sleep -Seconds 3
"--- antes del comando: hijo=$([W5]::Rect($child)) cliente=$([W5]::Cli($child)) style=0x{0:X8}" -f [W5]::St($child)

"--- post WM_COMMAND 40502 (IDM_FULLSCREEN) ---"
[void][W5]::PostMessageW($child, 0x0111, [IntPtr]40502, [IntPtr]::Zero)
$t0 = Get-Date
$prev = ''
while (((Get-Date) - $t0).TotalMilliseconds -lt 3000) {
    $s = "t={0,5} hijo={1} cliente={2} style=0x{3:X8}{4}" -f [int]((Get-Date)-$t0).TotalMilliseconds, [W5]::Rect($child), [W5]::Cli($child), [W5]::St($child), [W5]::Dec([W5]::St($child))
    if ($s -ne $prev) { $s; $prev = $s }
    Start-Sleep -Milliseconds 25
}

"--- post WM_COMMAND 40501 (IDM_WINDOW) ---"
[void][W5]::PostMessageW($child, 0x0111, [IntPtr]40501, [IntPtr]::Zero)
$t0 = Get-Date
$prev = ''
while (((Get-Date) - $t0).TotalMilliseconds -lt 2500) {
    $s = "t={0,5} hijo={1} cliente={2} style=0x{3:X8}{4}" -f [int]((Get-Date)-$t0).TotalMilliseconds, [W5]::Rect($child), [W5]::Cli($child), [W5]::St($child), [W5]::Dec([W5]::St($child))
    if ($s -ne $prev) { $s; $prev = $s }
    Start-Sleep -Milliseconds 25
}

[void][W5]::PostMessageW($child, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 5
if (-not $proc.HasExited) { $proc.Kill() }
[void][W5]::DestroyWindow($parent)
"fin"
