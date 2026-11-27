# Desde la raiz del repo, en PowerShell:
# powershell.exe -ExecutionPolicy Bypass -File .\compilers\Windows\Android\build.ps1 arm64

$ErrorActionPreference = 'Stop'
$dart = if ($env:ARCADE_DART) { $env:ARCADE_DART } else { 'dart' }
& $dart (Join-Path $PSScriptRoot '../../build.dart') 'Windows/Android' @args
exit $LASTEXITCODE
