#!/bin/sh
# Desde la raíz del repo:
# sh compilers/Unix/macOS/build.sh universal

set -eu
script_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
exec "${ARCADE_DART:-dart}" "$script_dir/../../build.dart" "Unix/macOS" "$@"
