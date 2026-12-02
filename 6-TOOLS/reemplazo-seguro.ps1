param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][string]$Old,
    [Parameter(Mandatory=$true)][string]$New,
    [int]$Count = 1
)

# Byte-safe literal replacement: Latin-1 maps every byte to one char, so the
# read/write round-trip preserves Shift-JIS comments exactly.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$text = [System.IO.File]::ReadAllText($Path, $enc)

# Normaliza los finales de linea de los patrones al estilo del archivo.
$crlf = $text.Contains("`r`n")
function Normalize([string]$s) {
    $t = $s -replace "`r`n", "`n"
    if ($crlf) { $t = $t -replace "`n", "`r`n" }
    return $t
}
$Old = Normalize $Old
$New = Normalize $New

$occurrences = ([regex]::Matches($text, [regex]::Escape($Old))).Count
if ($occurrences -ne $Count) {
    throw "Se esperaban $Count coincidencias en '$Path' y hay $occurrences"
}
$text = $text.Replace($Old, $New)
[System.IO.File]::WriteAllText($Path, $text, $enc)
"ok: $Path ($Count)"
