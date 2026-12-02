param([string]$Image = 'C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\juegos\Macross Skull Leader Complete Pack (1)_ES.hdi')

$src = @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class Probe {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
  [DllImport("kernel32.dll")] public static extern uint GetLastError();

  [StructLayout(LayoutKind.Sequential)]
  public struct COPYDATASTRUCT { public IntPtr dwData; public int cbData; public IntPtr lpData; }

  public static List<string> Tree(IntPtr root) {
    var list = new List<string>();
    EnumChildWindows(root, (h, l) => {
      var sb = new StringBuilder(256); GetClassName(h, sb, 256);
      uint pid; GetWindowThreadProcessId(h, out pid);
      list.Add(h.ToString("X") + " pid=" + pid + " class=" + sb);
      return true;
    }, IntPtr.Zero);
    return list;
  }

  public static string Send(IntPtr h, string path) {
    byte[] bytes = Encoding.Unicode.GetBytes(path + "\0");
    IntPtr mem = Marshal.AllocHGlobal(bytes.Length);
    Marshal.Copy(bytes, 0, mem, bytes.Length);
    var cds = new COPYDATASTRUCT { dwData = (IntPtr)0x50433938, cbData = bytes.Length, lpData = mem };
    IntPtr data = Marshal.AllocHGlobal(Marshal.SizeOf(cds));
    Marshal.StructureToPtr(cds, data, false);
    IntPtr result = IntPtr.Zero;
    IntPtr ok = SendMessageTimeout(h, 0x004A, IntPtr.Zero, data, 0x0002 | 0x0000, 5000, out result);
    uint err = GetLastError();
    Marshal.FreeHGlobal(data); Marshal.FreeHGlobal(mem);
    return "ok=" + ok + " result=" + result + " err=" + err;
  }
}
'@
Add-Type -TypeDefinition $src -Language CSharp | Out-Null

$proc = Get-Process GamingOverlayHost -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { "no hay GamingOverlayHost"; exit 1 }
"host pid=$($proc.Id) main=$($proc.MainWindowHandle)"
$tree = [Probe]::Tree($proc.MainWindowHandle)
$tree | ForEach-Object { "  $_" }
$target = $null
foreach ($line in $tree) { if ($line -match 'class=NP2-MainWindow') { $target = [IntPtr]::new([Convert]::ToInt64(($line -split ' ')[0], 16)); break } }
if (-not $target) { "NO se encontro NP2-MainWindow"; exit 2 }
"objetivo=$($target.ToString('X'))"
"envio: " + [Probe]::Send($target, $Image)
