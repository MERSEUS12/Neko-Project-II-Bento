$dir = "C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\emulador"
$exe = Join-Path $dir "np21nt.exe"
$rom = "C:\Users\MERSEUS\Desktop\Nueva carpeta (3)\juegos\Seishoujo Sentai-Lakers 3.HDI"
$ini = Join-Path $dir "np21nt.ini"
$guardado = "C:\Users\MERSEUS\AppData\Local\Temp\opencode\np21nt.ini.guardado"

Get-Process -Name np21nt -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 1
Copy-Item -LiteralPath $ini -Destination $guardado -Force
Remove-Item -LiteralPath $ini -Force

$p = Start-Process -FilePath $exe -ArgumentList $rom -WorkingDirectory $dir -PassThru
Start-Sleep -Seconds 7
$proc = Get-Process -Id $p.Id -ErrorAction SilentlyContinue
if ($proc) { "vivo. titulo=[$($proc.MainWindowTitle)]" } else { "el proceso termino" }
if ($proc) { & powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\MERSEUS\AppData\Local\Temp\opencode\captura_emu.ps1" }
