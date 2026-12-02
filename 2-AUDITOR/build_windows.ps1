$ErrorActionPreference = "Stop"

# Ejecutar desde cualquier directorio: el script resuelve su propia ubicación.
$ProjectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectDir

if ($env:OS -ne "Windows_NT") {
    throw "La compilación de Auditor.exe debe ejecutarse en Windows."
}

function Invoke-Checked {
    param([scriptblock]$Command, [string]$Description)
    & $Command
    if ($LASTEXITCODE -ne 0) {
        throw "$Description terminó con código $LASTEXITCODE."
    }
}

$PythonLauncher = Get-Command py -ErrorAction SilentlyContinue
if ($PythonLauncher) {
    $PythonCommand = { py -3.11 -m pip install -r requirements-build.txt }
    Invoke-Checked $PythonCommand "Instalación de dependencias"
    $TestCommand = { py -3.11 -m unittest discover -s tests -v }
    Invoke-Checked $TestCommand "Pruebas del auditor"
    $BuildCommand = { py -3.11 -m PyInstaller --noconfirm --clean --onefile --console --name Auditor auditor.py }
    Invoke-Checked $BuildCommand "Compilación PyInstaller"
} else {
    $PythonCommand = { python -m pip install -r requirements-build.txt }
    Invoke-Checked $PythonCommand "Instalación de dependencias"
    $TestCommand = { python -m unittest discover -s tests -v }
    Invoke-Checked $TestCommand "Pruebas del auditor"
    $BuildCommand = { python -m PyInstaller --noconfirm --clean --onefile --console --name Auditor auditor.py }
    Invoke-Checked $BuildCommand "Compilación PyInstaller"
}

$Exe = Join-Path $ProjectDir "dist\Auditor.exe"
if (-not (Test-Path -LiteralPath $Exe -PathType Leaf)) {
    throw "No se generó dist\Auditor.exe."
}
Write-Host "Auditor autónomo generado: $Exe"
