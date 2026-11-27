fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

find_prlctl() {
    if [ -n "${ARCADE_PRLCTL:-}" ]; then
        prlctl_path=$ARCADE_PRLCTL
        [ -f "$prlctl_path" ] && [ -x "$prlctl_path" ] ||
            fail "ARCADE_PRLCTL no apunta a un ejecutable: $prlctl_path"
    elif ! prlctl_path="$(command -v prlctl)"; then
        for app in '/Applications/Parallels Desktop.app' "${HOME:-}/Applications/Parallels Desktop.app"; do
            candidate="$app/Contents/MacOS/prlctl"
            if [ -x "$candidate" ]; then
                prlctl_path=$candidate
                break
            fi
        done
    fi
    [ -n "$prlctl_path" ]
}

check_parallels() {
    [ "$(uname -s)" = Darwin ] || fail 'Se requiere macOS con Parallels Desktop.'
    find_prlctl ||
        fail 'No encontré prlctl. Ejecutá compilers/Unix/Windows/setup.sh para instalar Parallels Desktop o indicá la ruta con ARCADE_PRLCTL.'
    ARCADE_WINDOWS_SHARE=${ARCADE_WINDOWS_SHARE:-"$repo/dist/.windows-vm"}
    guest_share=${ARCADE_WINDOWS_GUEST_SHARE:-'\\Mac\ARCAdeBuild'}
}

run_prlctl() {
    "$prlctl_path" "$@"
}

select_windows_vm() {
    [ -z "${ARCADE_WINDOWS_VM:-}" ] || return 0
    ARCADE_WINDOWS_VM='ARCAde Windows'
    if ! run_prlctl status "$ARCADE_WINDOWS_VM" >/dev/null 2>&1 &&
        run_prlctl status 'Windows 11' >/dev/null 2>&1; then
        ARCADE_WINDOWS_VM='Windows 11'
    fi
}

powershell() {
    encoded="$(printf '%s' "$1" | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\n')"
    run_prlctl exec "$ARCADE_WINDOWS_VM" --current-user powershell.exe \
        -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand "$encoded"
}

start_vm() {
    if ! LC_ALL=C run_prlctl status "$ARCADE_WINDOWS_VM" | grep -Eq ' is running[[:space:]]*$'; then
        run_prlctl start "$ARCADE_WINDOWS_VM"
    fi
}
