#!/bin/sh
# Para compilar Windows, ejecutá desde la raíz del repo en PowerShell de Windows:
# powershell.exe -ExecutionPolicy Bypass -File .\compilers\Windows\Windows\build.ps1 arm64

set -eu
script_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
exec "${ARCADE_DART:-dart}" "$script_dir/../../build.dart" "Unix/Windows" "$@"
