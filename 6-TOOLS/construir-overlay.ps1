param(
    [string]$Source = (Join-Path $env:USERPROFILE 'Downloads\Vista previa*Overlay CRT.html'),
    [string]$OutDir = 'E:\LABORATORIA IA\CONTENEDOR OVERLEY\frontend-overlay\1-FRONTED\overlay'
)

# Ensambla el overlay definitivo a partir de la vista previa entregada:
#  - quita el simulador de fetch y el aviso de "vista previa"
#  - separa el CSS y el JS en archivos propios del host
#  - inyecta la pestana Shader Plus (HTML/CSS/JS) desde herramientas\overlay-shaderplus.*
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

$text = [System.IO.File]::ReadAllText($Source, [System.Text.Encoding]::UTF8)

$styleStart = $text.IndexOf('<style>') + 7
$styleEnd = $text.IndexOf('</style>')
$css = $text.Substring($styleStart, $styleEnd - $styleStart)

# Fuera el fondo de maqueta. En el host la pagina debe quedar transparente para
# que DirectComposition muestre la ventana de NP2kai en las zonas sin overlay.
$css = [regex]::Replace($css, '(?m)^[ \t]*html body\{background:[^\r\n]*\r?\n', '')
$css = [regex]::Replace($css, '(?m)^[ \t]*\.pv-hint\{[^\r\n]*\r?\n', '')

# En el host la ventana chica es el propio emulador (658x461), no un movil: el panel
# debe seguir siendo proporcion (~46vw) para no tapar el juego.
$css = $css.Replace('.overlay{width:min(440px,94vw)', '.overlay{width:min(490px,46vw)')

# Fuera las fuentes remotas: el proyecto es local y el @import bloquea el render.
$css = [regex]::Replace($css, '(?m)^[ \t]*@import url\([^\r\n]*\r?\n', '')

$bodyStart = $text.IndexOf('<body>') + 6
$scriptStart = $text.IndexOf('<script>', $bodyStart)
$body = $text.Substring($bodyStart, $scriptStart - $bodyStart)

$jsStart = $text.IndexOf('<script>/* GamingOverlayHost') + '<script>/* GamingOverlayHost'.Length
$jsEnd = $text.LastIndexOf('</script>')
$js = '/* GamingOverlayHost' + $text.Substring($jsStart, $jsEnd - $jsStart)

# El puente nativo del contenedor (shader CRT, volumen y telemetria) no forma
# parte de la maqueta: es codigo del proyecto. Si existe, manda sobre el JS
# extraido para que reconstruir el overlay no pierda la integracion.
$hostJs = Join-Path $tools 'app-overlay.js'
if (Test-Path $hostJs) {
    $js = [System.IO.File]::ReadAllText($hostJs, [System.Text.Encoding]::UTF8)
}

# Fuera el aviso de vista previa (solo tiene sentido en la maqueta).
$body = [regex]::Replace($body, '(?s)\s*<div class="pv-hint">.*?</div>\s*', "`r`n")

$plusHtml = [System.IO.File]::ReadAllText("$tools\overlay-shaderplus.html", [System.Text.Encoding]::UTF8)
$tabMatch = [regex]::Match($plusHtml, '(?s)<!-- SHADER_PLUS_TAB -->(.*?)<!-- /SHADER_PLUS_TAB -->')
$panelMatch = [regex]::Match($plusHtml, '(?s)<!-- SHADER_PLUS_PANEL -->(.*?)<!-- /SHADER_PLUS_PANEL -->')
$tab = $tabMatch.Groups[1].Value.Trim("`r", "`n")
$panel = $panelMatch.Groups[1].Value.Trim("`r", "`n")

$saveTabStart = $body.IndexOf('<button class="tab" role="tab" data-tab="save" aria-selected="false">')
if ($saveTabStart -lt 0) { throw 'No se encontro la pestana Save State en la maqueta.' }
$saveTabEnd = $body.IndexOf('</button>', $saveTabStart) + '</button>'.Length
$saveTab = $body.Substring($saveTabStart, $saveTabEnd - $saveTabStart)
$body = $body.Remove($saveTabStart, $saveTabEnd - $saveTabStart).Insert($saveTabStart, $tab + "`r`n        " + $saveTab)

$savePanel = '<div class="overlay-scroll tab-panel" id="panel-save">'
if ($body.IndexOf($savePanel) -lt 0) { throw 'No se encontro el panel Save State en la maqueta.' }
$body = $body.Replace($savePanel, $panel + "`r`n`r`n      " + $savePanel)

$html = @"
<!doctype html>
<html lang="es">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>NEC PC-98 · Gaming Overlay CRT</title>
  <link rel="stylesheet" href="styles.css">
</head>
<body>
$($body.TrimEnd())
  <script src="app.js"></script>
</body>
</html>
"@

$proyectoCss = [System.IO.File]::ReadAllText("$tools\overlay-proyecto.css", [System.Text.Encoding]::UTF8)
$cssFinal = $css.TrimEnd() + "`n`n" + $proyectoCss.TrimEnd() + "`n"

[System.IO.File]::WriteAllText((Join-Path $OutDir 'index.html'), $html, $utf8)
[System.IO.File]::WriteAllText((Join-Path $OutDir 'styles.css'), $cssFinal.Replace("`r`n", "`n"), $utf8)
[System.IO.File]::WriteAllText((Join-Path $OutDir 'app.js'), $js.Replace("`r`n", "`n"), $utf8)

# Comprobaciones basicas del resultado.
$checks = [ordered]@{
    'tab shaderplus'   = $html.Contains('data-tab="shaderplus"')
    'panel shaderplus' = $html.Contains('id="panel-shaderplus"')
    'panel con opciones' = $html.Contains('id="sp-panel-best"') -and $html.Contains('id="sp-panel-retro"')
    'sin pv-hint'      = -not $html.Contains('pv-hint')
    'sin fetch falso'  = -not $html.Contains('window.fetch=async')
    'script app.js'    = $html.Contains('<script src="app.js"></script>')
    'js sin presets'   = -not $js.Contains('const PRESETS')
    'sin fondo maqueta' = -not $css.Contains('radial-gradient(circle at 30% 40%')
    'css transparente' = $css.Contains('html,body,.game-screen{background:transparent!important')
    'sin 94vw'         = -not $css.Contains('94vw')
    'sin fuentes web'  = -not $css.Contains('fonts.googleapis.com')
    'capa proyecto'    = $cssFinal.Contains('--fs: clamp(')
    'js puente host'   = $js.Contains('const bridge = window.chrome?.webview')
    'js shader host'   = $js.Contains('serializeProfile')
    'js shader plus'   = $js.Contains('serializeShaderPlus')
    'css shader plus'  = $cssFinal.Contains('.sp-card')
}
$checks.GetEnumerator() | ForEach-Object { "{0,-18} {1}" -f $_.Key, $_.Value }
"index.html: $((Get-Item (Join-Path $OutDir 'index.html')).Length) B"
"styles.css: $((Get-Item (Join-Path $OutDir 'styles.css')).Length) B"
"app.js:     $((Get-Item (Join-Path $OutDir 'app.js')).Length) B"
