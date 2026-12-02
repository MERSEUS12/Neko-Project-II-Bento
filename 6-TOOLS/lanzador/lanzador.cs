// Lanzador del frontend NEC PC-98: arranca iniciar_pc98.bat que esta a su lado.
using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Lanzador
{
    [STAThread]
    private static void Main()
    {
        string dir = Path.GetDirectoryName(Application.ExecutablePath);
        string bat = Path.Combine(dir, "iniciar_pc98.bat");

        if (!File.Exists(bat))
        {
            MessageBox.Show(
                "No se encuentra iniciar_pc98.bat junto al ejecutable.\n\n" +
                "Copia \"" + Path.GetFileName(Application.ExecutablePath) +
                "\" a la misma carpeta que iniciar_pc98.bat.",
                "NEC PC-98 Emulador", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        try
        {
            // ShellExecute abre el .bat con su propia ventana de consola.
            Process.Start(new ProcessStartInfo
            {
                FileName = bat,
                WorkingDirectory = dir,
                UseShellExecute = true
            });
            return;
        }
        catch (Exception)
        {
            // Si la asociacion de .bat no responde, se invoca cmd.exe directamente.
        }

        try
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = Environment.GetEnvironmentVariable("ComSpec") ?? "cmd.exe",
                Arguments = "/c \"\"" + bat + "\"\"",
                WorkingDirectory = dir,
                UseShellExecute = true
            });
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                "No se pudo iniciar el emulador.\n\n" + ex.Message,
                "NEC PC-98 Emulador", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
