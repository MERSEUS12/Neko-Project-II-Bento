Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class WEnum {
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int max);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int idx);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  public static List<IntPtr> Children(IntPtr parent) {
    var list = new List<IntPtr>();
    EnumChildWindows(parent, (h, l) => { list.Add(h); return true; }, IntPtr.Zero);
    return list;
  }
  public static string Info(IntPtr h) {
    var cls = new StringBuilder(256); GetClassName(h, cls, 256);
    RECT wr, cr; GetWindowRect(h, out wr); GetClientRect(h, out cr);
    int style = GetWindowLong(h, -16);
    return string.Format("hwnd={0} cls={1} rect={2}x{3} client={4}x{5} style=0x{6:X} visible={7}",
      h, cls, wr.Right - wr.Left, wr.Bottom - wr.Top,
      cr.Right - cr.Left, cr.Bottom - cr.Top, style, IsWindowVisible(h));
  }
}
"@
function Dump([string]$tag) {
  $p = Get-Process GamingOverlayHost -EA SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $p) { Write-Output "${tag}: NO HOST"; return }
  Write-Output "=== ${tag} (host hwnd=$($p.MainWindowHandle)) ==="
  Write-Output ("  HOST " + [WEnum]::Info($p.MainWindowHandle))
  foreach ($c in [WEnum]::Children($p.MainWindowHandle)) {
    Write-Output ("  CHILD " + [WEnum]::Info($c))
    foreach ($g in [WEnum]::Children($c)) {
      Write-Output ("    GRAND " + [WEnum]::Info($g))
    }
  }
}
