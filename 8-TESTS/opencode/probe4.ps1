param(
  [string]$Image = 'C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\juegos\Seishoujo Sentai-Lakers 3.HDI',
  [string]$Shot  = 'C:\Users\MERSEUS\AppData\Local\Temp\opencode\np2-after.png',
  [int]$Timeout = 15000
)

$src = @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class Play {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
  [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("kernel32.dll")] public static extern uint GetLastError();

  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct COPYDATASTRUCT { public IntPtr dwData; public int cbData; public IntPtr lpData; }

  public static IntPtr FindMain(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid) {
        var sb = new StringBuilder(256); GetClassName(h, sb, 256);
        if (sb.ToString() == "NP2-MainWindow") { found = h; return false; }
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public delegate bool EnumWindowsProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);

  public static string Ping(IntPtr h, uint timeout) {
    IntPtr result = IntPtr.Zero;
    IntPtr ok = SendMessageTimeout(h, 0x0000, IntPtr.Zero, IntPtr.Zero, 0x0002, timeout, out result);
    return "WM_NULL ok=" + ok + " err=" + GetLastError() + " hung=" + IsHungAppWindow(h);
  }

  public static string Send(IntPtr h, string path, uint timeout) {
    byte[] bytes = Encoding.Unicode.GetBytes(path + "\0");
    IntPtr mem = Marshal.AllocHGlobal(bytes.Length);
    Marshal.Copy(bytes, 0, mem, bytes.Length);
    var cds = new COPYDATASTRUCT { dwData = (IntPtr)0x50433938, cbData = bytes.Length, lpData = mem };
    IntPtr data = Marshal.AllocHGlobal(Marshal.SizeOf(cds));
    Marshal.StructureToPtr(cds, data, false);
    IntPtr result = IntPtr.Zero;
    IntPtr ok = SendMessageTimeout(h, 0x004A, IntPtr.Zero, data, 0x0002, timeout, out result);
    uint err = GetLastError();
    Marshal.FreeHGlobal(data); Marshal.FreeHGlobal(mem);
    return "COPYDATA ok=" + ok + " result=" + result + " err=" + err;
  }
}
'@
Add-Type -TypeDefinition $src -Language CSharp | Out-Null

$proc = Get-Process NP21kai_windows -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { 'no hay NP21kai_windows'; exit 1 }
$hwnd = [Play]::FindMain([uint32]$proc.Id)
if ($hwnd -eq [IntPtr]::Zero) { 'sin NP2-MainWindow'; exit 2 }
"pid=$($proc.Id) hwnd=$($hwnd.ToString('X'))"
"titulo antes: $($proc.MainWindowTitle)"
"ping antes : " + [Play]::Ping($hwnd, 1000)

$sw = [Diagnostics.Stopwatch]::StartNew()
$res = [Play]::Send($hwnd, $Image, $Timeout)
$sw.Stop()
"envio: $res  ($([int]$sw.ElapsedMilliseconds) ms)"
Start-Sleep -Seconds 1
"ping despues: " + [Play]::Ping($hwnd, 1000)

Add-Type -AssemblyName System.Drawing
Start-Sleep -Seconds 5
[Play]::SetForegroundWindow($hwnd) | Out-Null
Start-Sleep -Milliseconds 700
$r = New-Object Play+RECT
[Play]::GetWindowRect($hwnd, [ref]$r) | Out-Null
"rect: $($r.L),$($r.T) - $($r.R),$($r.B)"
$w = $r.R - $r.L; $h = $r.B - $r.T
if ($w -gt 0 -and $h -gt 0) {
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
  $bmp.Save($Shot, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  "captura=$Shot"
}
