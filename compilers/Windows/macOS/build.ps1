# Para compilar macOS, ejecuta desde la raiz del repo en una terminal de macOS:
# sh compilers/Unix/macOS/build.sh universal

$ErrorActionPreference = 'Stop'
$dart = if ($env:ARCADE_DART) { $env:ARCADE_DART } else { 'dart' }
& $dart (Join-Path $PSScriptRoot '../../build.dart') 'Windows/macOS' @args
exit $LASTEXITCODE
