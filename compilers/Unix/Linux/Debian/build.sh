#!/bin/sh
# Desde la raíz del repo:
# sh compilers/Unix/Linux/Debian/build.sh x64

set -eu
script_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
exec "${ARCADE_DART:-dart}" "$script_dir/../../../build.dart" "Unix/Linux/Debian" "$@"
