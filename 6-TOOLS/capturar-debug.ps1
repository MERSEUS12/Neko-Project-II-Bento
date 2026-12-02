param(
    [string]$Emu = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\ejecucion\NP21kai_windows.exe',
    [int]$Segundos = 12
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public class DbgView {
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    static extern IntPtr CreateFileMapping(IntPtr hFile, IntPtr sec, uint prot, uint hi, uint lo, string name);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern IntPtr MapViewOfFile(IntPtr map, uint access, uint hi, uint lo, UIntPtr bytes);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    static extern IntPtr CreateEvent(IntPtr sec, bool manual, bool initial, string name);
    [DllImport("kernel32.dll")] static extern bool SetEvent(IntPtr h);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll")] static extern bool UnmapViewOfFile(IntPtr p);

    public static List<string> Lines = new List<string>();
    static bool _run;
    static Thread _t;

    public static void Start() {
        IntPtr map = CreateFileMapping(new IntPtr(-1), IntPtr.Zero, 0x04, 0, 4096, "DBWIN_BUFFER");
        if (map == IntPtr.Zero) throw new Exception("DBWIN_BUFFER map: " + Marshal.GetLastWin32Error());
        IntPtr view = MapViewOfFile(map, 0x0004, 0, 0, (UIntPtr)4096);
        if (view == IntPtr.Zero) throw new Exception("MapView: " + Marshal.GetLastWin32Error());
        IntPtr ready = CreateEvent(IntPtr.Zero, false, false, "DBWIN_BUFFER_READY");
        IntPtr data = CreateEvent(IntPtr.Zero, false, false, "DBWIN_DATA_READY");
        _run = true;
        _t = new Thread(() => {
            SetEvent(ready);
            while (_run) {
                if (WaitForSingleObject(data, 200) != 0) continue;
                int pid = Marshal.ReadInt32(view);
                string s = Marshal.PtrToStringAnsi(new IntPtr(view.ToInt64() + 4));
                lock (Lines) { Lines.Add(pid + ": " + (s ?? "")); }
                SetEvent(ready);
            }
        });
        _t.IsBackground = true;
        _t.Start();
    }

    public static void Stop() { _run = false; }

    public static string Drain() {
        lock (Lines) {
            string s = string.Join("\n", Lines.ToArray());
            Lines.Clear();
            return s;
        }
    }
}
"@

[DbgView]::Start()

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W6 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll", EntryPoint="CreateWindowExW", CharSet=CharSet.Unicode)]
    public static extern IntPtr CreateWindowEx(uint ex, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
    [DllImport("user32.dll")] public static extern bool DestroyWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static string Rect(IntPtr h){ RECT r; GetWindowRect(h,out r); return String.Format("{0}x{1}", r.Right-r.Left, r.Bottom-r.Top); }
}
"@

$parent = [W6]::CreateWindowEx(0, "STATIC", "NP2 dbg parent", 0x10CF0000, 0, 0, 1920, 1080, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
[void][W6]::ShowWindow($parent, 1)

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Emu
$psi.Arguments = "/parenthwnd:$($parent.ToInt64())"
$psi.WorkingDirectory = Split-Path $Emu
$psi.UseShellExecute = $false
$proc = [System.Diagnostics.Process]::Start($psi)
Start-Sleep -Seconds 3

"--- debug hasta aqui ---"
[DbgView]::Drain()

$child = [IntPtr]::Zero
[void][W6]::EnumChildWindows($parent, [W6+EnumProc]{ param($h,$l) if([W6]::Cls($h) -eq 'NP2-MainWindow'){ $script:child = $h }; return $true }, [IntPtr]::Zero)
"hijo=0x{0:X} {1}" -f $child.ToInt64(), [W6]::Rect($child)

"--- IDM_FULLSCREEN ---"
[void][W6]::PostMessageW($child, 0x0111, [IntPtr]40502, [IntPtr]::Zero)
Start-Sleep -Seconds 2
"hijo tras fullscreen: $([W6]::Rect($child))"
[DbgView]::Drain()

"--- IDM_WINDOW ---"
[void][W6]::PostMessageW($child, 0x0111, [IntPtr]40501, [IntPtr]::Zero)
Start-Sleep -Seconds 2
"hijo tras window: $([W6]::Rect($child))"
[DbgView]::Drain()

[void][W6]::PostMessageW($child, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 3
if (-not $proc.HasExited) { $proc.Kill() }
[void][W6]::DestroyWindow($parent)
[DbgView]::Stop()
"fin"
