#!/bin/sh
set -eu

script_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
. "$script_dir/parallels.sh"

case "${1:-}" in
    x64|arm64) arch=$1; targets=$1 ;;
    universal) arch=$1; targets='arm64 x64' ;;
    *) fail 'Uso: build.sh x64 | arm64 | universal' ;;
esac
[ "$#" -eq 1 ] || fail 'Pasá una sola arquitectura.'
repo="$(cd "$script_dir/../../.." && pwd -P)"
check_parallels
select_windows_vm
sha="$(git -C "$repo" rev-parse --verify 'HEAD^{commit}')"
share="$(cd -- "$ARCADE_WINDOWS_SHARE" && pwd -P)"
stage="$(mktemp -d "$share/arcade-build.XXXXXXXX")"
pending=''
cleanup() {
    if [ -n "$pending" ]; then rm -f -- "$pending"; fi
    rm -f -- "$stage/source.tar" "$stage/build.ps1" "$stage/"*.exe
    rmdir -- "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

git -C "$repo" archive --format=tar --output="$stage/source.tar" "$sha"
cp "$script_dir/guest-build.ps1" "$stage/build.ps1"

start_vm

guest_stage="$guest_share\\${stage##*/}"
guest_literal="$(printf '%s' "$guest_stage" | sed "s/'/''/g")"
attempt=0
until probe="$(powershell "if (Test-Path -LiteralPath '$guest_literal\\source.tar') { 'ARCADE_BUILD_READY' }" 2>&1)" &&
    printf '%s\n' "$probe" | grep -q 'ARCADE_BUILD_READY'; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 30 ]; then
        printf '%s\n' "$probe" >&2
        fail "Windows no pudo acceder a $guest_stage. Revisá Parallels Tools, la sesión de Windows y la carpeta compartida."
    fi
    sleep 4
done

printf 'Compilando Windows %s desde %s en %s.\n' "$arch" "$sha" "$ARCADE_WINDOWS_VM"
powershell "\$ErrorActionPreference = 'Stop'; & '$guest_literal\\build.ps1' -Architecture '$arch'"

for target in $targets; do
    set -- "$stage"/ARCAde-*-windows-"$target".exe
    [ "$#" -eq 1 ] && [ -s "$1" ] || fail "La VM no devolvió un instalador válido para Windows $target."
done
output="$repo/dist/Windows"
mkdir -p "$output"
for target in $targets; do
    for artifact in "$stage"/ARCAde-*-windows-"$target".exe; do
        pending="$(mktemp "$output/.arcade-windows.XXXXXXXX")"
        cp "$artifact" "$pending"
        mv -f -- "$pending" "$output/${artifact##*/}"
        pending=''
        printf 'Compilado: %s\n' "$output/${artifact##*/}"
    done
done
