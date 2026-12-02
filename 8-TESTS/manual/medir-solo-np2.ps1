param(
    [string]$Exe = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local\NP21kai_windows.exe',
    [string]$Dir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\prueba-local'
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class ME {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    public static string Cls(IntPtr h){ var b=new StringBuilder(256); GetClassNameW(h,b,b.Capacity); return b.ToString(); }
    public static int Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h, out p); return (int)p; }
}
"@
Get-Process -Name 'NP21kai_windows' -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 300
$p = Start-Process -FilePath $Exe -WorkingDirectory $Dir -PassThru
Start-Sleep -Seconds 7
$script:ventana = [IntPtr]::Zero
[void][ME]::EnumWindows([ME+EnumProc]{
    param($h,$l)
    if ([ME]::Pid($h) -eq $p.Id -and [ME]::IsWindowVisible($h)) {
        $b = New-Object System.Text.StringBuilder 256
        [void][ME]::GetClassNameW($h,$b,256)
        if ($b.ToString() -like 'NP2*') { $script:ventana = $h }
    }
    return $true
}, [IntPtr]::Zero)
if ($script:ventana -eq [IntPtr]::Zero) {
    "no se encontro la ventana principal de NP2kai"
} else {
    $w = New-Object ME+RECT; [void][ME]::GetWindowRect($script:ventana, [ref]$w)
    $c = New-Object ME+RECT; [void][ME]::GetClientRect($script:ventana, [ref]$c)
    "clase:    $([ME]::Cls($script:ventana))"
    "ventana:  $($w.Right-$w.Left) x $($w.Bottom-$w.Top)"
    "cliente:  $($c.Right-$c.Left) x $($c.Bottom-$c.Top)"
    "estilo:   0x{0:X8}" -f ([ME]::GetWindowLongPtr($script:ventana, -16).ToInt64())
}
[void][ME]::PostMessageW($script:ventana, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep -Seconds 2
if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
