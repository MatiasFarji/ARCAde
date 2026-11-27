# Desde la raiz del repo, en PowerShell:
# powershell.exe -ExecutionPolicy Bypass -File .\compilers\Windows\Windows\build.ps1 arm64

$ErrorActionPreference = 'Stop'
$dart = if ($env:ARCADE_DART) { $env:ARCADE_DART } else { 'dart' }
& $dart (Join-Path $PSScriptRoot '../../build.dart') 'Windows/Windows' @args
exit $LASTEXITCODE
