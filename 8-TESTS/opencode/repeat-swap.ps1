param([int]$Count = 3)
$src = @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class P5 {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
  [StructLayout(LayoutKind.Sequential)] public struct COPYDATASTRUCT { public IntPtr dwData; public int cbData; public IntPtr lpData; }
  public static IntPtr FindMain(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid) { var sb = new StringBuilder(256); GetClassName(h, sb, 256); if (sb.ToString() == "NP2-MainWindow") { found = h; return false; } }
      return true; }, IntPtr.Zero);
    return found;
  }
  public static string Send(IntPtr h, string path, uint timeout) {
    byte[] b = Encoding.Unicode.GetBytes(path + "\0");
    IntPtr mem = Marshal.AllocHGlobal(b.Length); Marshal.Copy(b, 0, mem, b.Length);
    var cds = new COPYDATASTRUCT { dwData = (IntPtr)0x50433938, cbData = b.Length, lpData = mem };
    IntPtr data = Marshal.AllocHGlobal(Marshal.SizeOf(cds)); Marshal.StructureToPtr(cds, data, false);
    IntPtr result = IntPtr.Zero;
    IntPtr ok = SendMessageTimeout(h, 0x004A, IntPtr.Zero, data, 0x0002, timeout, out result);
    Marshal.FreeHGlobal(data); Marshal.FreeHGlobal(mem);
    return "ok=" + ok + " result=" + result;
  }
}
'@
Add-Type -TypeDefinition $src -Language CSharp | Out-Null
$macross = 'C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\juegos\Macross Skull Leader Complete Pack (1)_ES.hdi'
$lakers  = 'C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\juegos\Seishoujo Sentai-Lakers 3.HDI'
$p = Get-Process NP21kai_windows -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { 'sin emulador'; exit 1 }
$h = [P5]::FindMain([uint32]$p.Id)
$plan = @($macross, $macross, $lakers, $lakers, $macross)
foreach ($img in $plan) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $r = [P5]::Send($h, $img, 15000)
  $sw.Stop()
  Start-Sleep -Seconds 2
  $p.Refresh()
  "{0,-28} {1} ({2} ms) titulo='{3}'" -f (Split-Path $img -Leaf).Substring(0, [Math]::Min(26,(Split-Path $img -Leaf).Length)), $r, $sw.ElapsedMilliseconds, $p.MainWindowTitle
}
