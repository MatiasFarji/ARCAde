#!/bin/sh
set -eu

script_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
. "$script_dir/parallels.sh"
[ "$#" -le 1 ] || fail 'Uso: setup.sh [arm64 | x64 | universal]'
arch=${1:-native}
case "$arch" in
    native|arm64|x64|universal) ;;
    *) fail 'Uso: setup.sh [arm64 | x64 | universal]' ;;
esac
[ "$(uname -s)" = Darwin ] || fail 'Se requiere macOS con Parallels Desktop.'
if ! find_prlctl; then
    for app in '/Applications/Parallels Desktop.app' "${HOME:-}/Applications/Parallels Desktop.app"; do
        [ ! -d "$app" ] ||
            fail "Encontré $app, pero falta prlctl. Revisá la instalación o indicá el ejecutable con ARCADE_PRLCTL."
    done
    if ! brew_path="$(command -v brew)"; then
        for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
            if [ -x "$candidate" ]; then
                brew_path=$candidate
                break
            fi
        done
        [ -n "$brew_path" ] ||
            fail 'Instalá Homebrew desde https://brew.sh y volvé a ejecutar setup.sh.'
    fi
    printf '%s\n' 'Instalando Parallels Desktop mediante Homebrew...'
    "$brew_path" install --cask parallels
fi
repo="$(cd "$script_dir/../../.." && pwd -P)"
check_parallels
if ! vm_list="$(run_prlctl list -a 2>&1)"; then
    case "$vm_list" in
        *'Failed to initialize Parallels Desktop in unattended mode.'*)
            app=${prlctl_path%/Contents/MacOS/prlctl}
            if [ "$app" = "$prlctl_path" ]; then
                app='/Applications/Parallels Desktop.app'
                if [ ! -x "$app/Contents/MacOS/inittool2" ]; then
                    app="${HOME:?}/Applications/Parallels Desktop.app"
                fi
            fi
            inittool="$app/Contents/MacOS/inittool2"
            [ -x "$inittool" ] ||
                fail 'No encontré inittool2. Indicá la ruta a prlctl dentro de Parallels Desktop con ARCADE_PRLCTL.'
            printf '%s\n' 'Inicializando Parallels Desktop. macOS puede pedir tu contraseña de administrador.'
            sudo "$inittool" init -b "$app"
            if ! vm_list="$(run_prlctl list -a 2>&1)"; then
                printf '%s\n' "$vm_list" >&2
                printf 'Para completar el primer inicio desde Terminal, ejecutá:\n  open "%s"\n' "$app" >&2
                fail 'Parallels sigue sin habilitar prlctl después de inittool2. Completá los pasos que indique la app y volvé a ejecutar setup.sh.'
            fi ;;
        *)
            printf '%s\n' "$vm_list" >&2
            fail 'Parallels no está listo para administrar VMs. Revisá la activación y los permisos de macOS.' ;;
    esac
fi
select_windows_vm
if ! run_prlctl status "$ARCADE_WINDOWS_VM" >/dev/null 2>&1; then
    if [ -z "${ARCADE_WINDOWS_TEMPLATE:-}" ]; then
        fail "No encontré la VM '$ARCADE_WINDOWS_VM'. Indicá una plantilla de Windows registrada en Parallels con ARCADE_WINDOWS_TEMPLATE o seleccioná una VM existente con ARCADE_WINDOWS_VM."
    fi
    printf 'Creando %s a partir de la plantilla %s.\n' "$ARCADE_WINDOWS_VM" "$ARCADE_WINDOWS_TEMPLATE"
    run_prlctl create "$ARCADE_WINDOWS_VM" --ostemplate "$ARCADE_WINDOWS_TEMPLATE"
fi

mkdir -p -- "$ARCADE_WINDOWS_SHARE"
share="$(cd -- "$ARCADE_WINDOWS_SHARE" && pwd -P)"
if [ -z "${ARCADE_WINDOWS_GUEST_SHARE:-}" ]; then
    run_prlctl set "$ARCADE_WINDOWS_VM" --shared-profile off --shf-host-defined off --shf-host on
    if ! run_prlctl set "$ARCADE_WINDOWS_VM" --shf-host-set ARCAdeBuild --path "$share" --mode rw --enable; then
        run_prlctl set "$ARCADE_WINDOWS_VM" --shf-host-add ARCAdeBuild --path "$share" --mode rw --enable
    fi
fi
start_vm

if ! run_prlctl exec "$ARCADE_WINDOWS_VM" cmd.exe /c exit 0 >/dev/null 2>&1; then
    printf '%s\n' 'Esperando a que arranque Windows...'
    sleep 15
    if ! run_prlctl exec "$ARCADE_WINDOWS_VM" cmd.exe /c exit 0 >/dev/null 2>&1; then
        printf '%s\n' 'Solicitando la instalación de Parallels Tools. Aceptá el instalador y reiniciá Windows si lo pide.'
        run_prlctl installtools "$ARCADE_WINDOWS_VM" ||
            printf '%s\n' 'Parallels no pudo iniciar la instalación. Revisá Actions → Install Parallels Tools.' >&2
    fi
fi

stage="$(mktemp -d "$share/arcade-setup.XXXXXXXX")"
cleanup() {
    rm -f -- "$stage/setup.ps1" "$stage/setup.tar" "$stage/setup-complete" "$stage/setup-error"
    rmdir -- "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

COPYFILE_DISABLE=1 tar -cf "$stage/setup.tar" -C "$repo" \
    compilers/Windows/Windows/setup.ps1 apps/arcade/config/google-oauth-desktop.json
cp "$script_dir/guest-setup.ps1" "$stage/setup.ps1"
guest_stage="$guest_share\\${stage##*/}"
guest_literal="$(printf '%s' "$guest_stage" | sed "s/'/''/g")"
printf '%s\n' 'Esperando Parallels Tools, la sesión de Windows y la carpeta compartida...'
attempt=0
until probe="$(powershell "if (Test-Path -LiteralPath '$guest_literal\\setup.ps1') { 'ARCADE_SETUP_READY' }" 2>&1)" &&
    printf '%s\n' "$probe" | grep -q 'ARCADE_SETUP_READY'; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 60 ]; then
        printf '%s\n' "$probe" >&2
        fail "Windows no pudo acceder a $guest_stage. Terminá la instalación de Parallels Tools e iniciá sesión en Windows antes de reintentar."
    fi
    sleep 5
done

printf '%s\n' 'Preparando Flutter, Visual Studio e Inno Setup. Windows puede pedir autorización de administrador.'
if ! powershell "\$ErrorActionPreference = 'Stop'; & '$guest_literal\\setup.ps1' -Architecture '$arch'" ||
    [ ! -f "$stage/setup-complete" ]; then
    if [ -f "$stage/setup-error" ]; then cat "$stage/setup-error" >&2; fi
    fail 'Windows no confirmó el setup. Revisá si hay un aviso de administrador, un instalador abierto o un reinicio pendiente en la VM.'
fi
printf '%s\n' 'Entorno listo. Ejecutá build.sh con la arquitectura seleccionada.'
