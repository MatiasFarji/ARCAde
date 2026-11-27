# Desde la raiz del repo, en PowerShell:
# powershell.exe -ExecutionPolicy Bypass -File .\compilers\Windows\Linux\CentOS\build.ps1 x64

$ErrorActionPreference = 'Stop'
$dart = if ($env:ARCADE_DART) { $env:ARCADE_DART } else { 'dart' }
& $dart (Join-Path $PSScriptRoot '../../../build.dart') 'Windows/Linux/CentOS' @args
exit $LASTEXITCODE
