param([string]$Image = 'C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\juegos\Macross Skull Leader Complete Pack (1)_ES.hdi')

$src = @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class Probe2 {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
  [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr h);
  [DllImport("kernel32.dll")] public static extern uint GetLastError();

  [StructLayout(LayoutKind.Sequential)]
  public struct COPYDATASTRUCT { public IntPtr dwData; public int cbData; public IntPtr lpData; }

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

$proc = Get-Process GamingOverlayHost -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) { "no hay GamingOverlayHost"; exit 1 }
$tree = New-Object System.Collections.Generic.List[string]
[Probe2]::EnumChildWindows($proc.MainWindowHandle, { param($h,$l) $sb = New-Object System.Text.StringBuilder 256; [void][Probe2]::GetClassName($h,$sb,256); $script:tree.Add($h.ToString('X') + ' class=' + $sb.ToString()); return $true }, [IntPtr]::Zero) | Out-Null
$target = $null
foreach ($line in $script:tree) { if ($line -match 'class=NP2-MainWindow') { $target = [IntPtr]::new([Convert]::ToInt64(($line -split ' ')[0], 16)); break } }
if (-not $target) { "NO NP2-MainWindow"; $script:tree; exit 2 }
"objetivo=$($target.ToString('X'))"
"ping 1s : " + [Probe2]::Ping($target, 1000)
"copy 20s: " + [Probe2]::Send($target, $Image, 20000)
"ping 1s : " + [Probe2]::Ping($target, 1000)
