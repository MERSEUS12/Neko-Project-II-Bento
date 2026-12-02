param(
    [string]$HostExe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\GamingOverlayHost.exe'
)
$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public class Probe {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern IntPtr OpenFileMappingW(uint access, bool inherit, string name);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern IntPtr MapViewOfFile(IntPtr map, uint access, uint hi, uint lo, UIntPtr bytes);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool DuplicateHandle(IntPtr srcProc, IntPtr src, IntPtr dstProc, out IntPtr dst,
        uint access, bool inherit, uint options);
    [DllImport("kernel32.dll")] public static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] public static extern bool UnmapViewOfFile(IntPtr v);

    [StructLayout(LayoutKind.Sequential, Pack=8)]
    public struct State {
        public uint magic; public uint version; public uint struct_size;
        public int sequence; public int generation;
        public uint width; public uint height; public uint format; public uint write_index;
        public ulong handles0; public ulong handles1;
        public long frame_counter; public ulong updated_tick_ms;
        public ulong r0,r1,r2,r3,r4,r5,r6,r7;
    }

    public static string ProbeIt(uint pid) {
        IntPtr map = OpenFileMappingW(4, false, "Local\\NP2kaiShaderFrame");
        if (map == IntPtr.Zero) return "mapping: error " + Marshal.GetLastWin32Error();
        IntPtr view = MapViewOfFile(map, 4, 0, 0, (UIntPtr)104);
        if (view == IntPtr.Zero) { CloseHandle(map); return "mapview: error " + Marshal.GetLastWin32Error(); }
        State s = (State)Marshal.PtrToStructure(view, typeof(State));
        UnmapViewOfFile(view); CloseHandle(map);

        string text = String.Format("magic=0x{0:X} ver={1} size={2} seq={3} gen={4} {5}x{6} fmt={7} write={8} h0=0x{9:X} h1=0x{10:X} frames={11}",
            s.magic, s.version, s.struct_size, s.sequence, s.generation, s.width, s.height, s.format,
            s.write_index, s.handles0, s.handles1, s.frame_counter);

        IntPtr proc = OpenProcess(0x0040 /*PROCESS_DUP_HANDLE*/, false, pid);
        if (proc == IntPtr.Zero) return text + "\nOpenProcess: error " + Marshal.GetLastWin32Error();
        foreach (ulong hv in new ulong[] { s.handles0, s.handles1 }) {
            IntPtr dup;
            bool ok = DuplicateHandle(proc, (IntPtr)(long)hv, GetCurrentProcess(), out dup, 0, false, 2 /*SAME_ACCESS*/);
            int err = Marshal.GetLastWin32Error();
            text += String.Format("\nduplicar 0x{0:X}: ok={1} err={2} dup=0x{3:X}", hv, ok, ok ? 0 : err, ok ? dup.ToInt64() : 0);
            if (ok) CloseHandle(dup);
        }
        CloseHandle(proc);
        return text;
    }
}
"@

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $HostExe
$psi.WorkingDirectory = Split-Path $HostExe
$psi.UseShellExecute = $false
$hostProc = [System.Diagnostics.Process]::Start($psi)
"host pid=$($hostProc.Id)"

for ($i = 1; $i -le 12; $i++) {
    Start-Sleep -Seconds 1
    $np2 = Get-Process NP21kai_windows -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $np2) { "t=${i}s: sin NP2"; continue }
    "--- t=${i}s np2 pid=$($np2.Id) ---"
    [Probe]::ProbeIt([uint32]$np2.Id)
}

try { if (-not $hostProc.HasExited) { $hostProc.CloseMainWindow() | Out-Null } } catch {}
Start-Sleep -Seconds 3
if (-not $hostProc.HasExited) { $hostProc.Kill() }
Get-Process NP21kai_windows -ErrorAction SilentlyContinue | ForEach-Object { $_.Kill() }
"fin"
