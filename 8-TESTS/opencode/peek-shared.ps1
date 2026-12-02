Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public class SharedPeek {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern IntPtr OpenFileMappingW(uint access, bool inherit, string name);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern IntPtr MapViewOfFile(IntPtr map, uint access, uint hi, uint lo, UIntPtr bytes);
    [DllImport("kernel32.dll")]
    public static extern bool UnmapViewOfFile(IntPtr view);
    [DllImport("kernel32.dll")]
    public static extern bool CloseHandle(IntPtr h);

    [StructLayout(LayoutKind.Sequential, Pack=8)]
    public struct State {
        public uint magic;
        public uint version;
        public uint struct_size;
        public int sequence;
        public int generation;
        public uint width;
        public uint height;
        public uint format;
        public uint write_index;
        public ulong handles0;
        public ulong handles1;
        public long frame_counter;
        public ulong updated_tick_ms;
        public ulong r0, r1, r2, r3, r4, r5, r6, r7;
    }

    public static string Peek() {
        IntPtr map = OpenFileMappingW(0x0004 /*FILE_MAP_READ*/, false, "Local\\NP2kaiShaderFrame");
        if (map == IntPtr.Zero) return "abrir mapping fallo=" + Marshal.GetLastWin32Error();
        IntPtr view = MapViewOfFile(map, 0x0004, 0, 0, (UIntPtr)104);
        if (view == IntPtr.Zero) { CloseHandle(map); return "mapear fallo=" + Marshal.GetLastWin32Error(); }
        State s = (State)Marshal.PtrToStructure(view, typeof(State));
        string text = String.Format(
            "magic=0x{0:X8} version={1} size={2} seq={3} gen={4} {5}x{6} fmt={7} write={8} h0=0x{9:X} h1=0x{10:X} frames={11} tick={12}",
            s.magic, s.version, s.struct_size, s.sequence, s.generation, s.width, s.height, s.format,
            s.write_index, s.handles0, s.handles1, s.frame_counter, s.updated_tick_ms);
        UnmapViewOfFile(view);
        CloseHandle(map);
        return text;
    }
}
"@
[SharedPeek]::Peek()