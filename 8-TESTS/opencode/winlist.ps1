$ErrorActionPreference = 'Continue'
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class WinList {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string All() {
        var sb = new StringBuilder();
        EnumWindows(new EnumProc(delegate(IntPtr h, IntPtr p) {
            uint pid; GetWindowThreadProcessId(h, out pid);
            var cls = new StringBuilder(128); GetClassNameW(h, cls, cls.Capacity);
            var txt = new StringBuilder(256); GetWindowTextW(h, txt, txt.Capacity);
            string c = cls.ToString();
            if (c.Contains("GamingOverlayHost") || c.Contains("NP2") || c.Contains("Chrome_WidgetWin")) {
                RECT r; GetWindowRect(h, out r);
                sb.AppendLine(string.Format("hwnd=0x{0:X} pid={1} class={2} visible={3} rect=({4},{5})-({6},{7}) {8}x{9} title={10}",
                    h.ToInt64(), pid, c, IsWindowVisible(h), r.Left, r.Top, r.Right, r.Bottom,
                    r.Right - r.Left, r.Bottom - r.Top, txt.ToString()));
            }
            return true;
        }), IntPtr.Zero);
        return sb.ToString();
    }
}
"@
"=== ventanas (todos los procesos) ==="
[WinList]::All()
"=== procesos ==="
Get-Process GamingOverlayHost,NP21kai_windows -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime,MainWindowTitle | Format-Table -AutoSize
"=== pid guardado ==="
Get-Content "$env:TEMP\sp-host-pid.txt" -ErrorAction SilentlyContinue
