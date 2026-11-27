#!/bin/sh
set -eu

app_id=com.example.arcade
state="$HOME/.local/state/$app_id"

remember() {
  mkdir -p -- "$state"
  for base in "${XDG_DATA_HOME:-}" "${XDG_CACHE_HOME:-}" "${XDG_CONFIG_HOME:-}" "${TMPDIR:-}"; do
    case "$base" in
      /*) ;;
      *) continue ;;
    esac
    case "$base" in
      "$HOME/.local/share"|"$HOME/.cache"|"$HOME/.config"|/tmp) continue ;;
      *'
'*) continue ;;
    esac
    if ! grep -Fxq -- "$base" "$state/locations" 2>/dev/null; then
      printf '%s\n' "$base" >> "$state/locations"
    fi
  done
}

locations() {
  printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}" \
    "${XDG_CACHE_HOME:-$HOME/.cache}" "${XDG_CONFIG_HOME:-$HOME/.config}" \
    "$HOME/.local/share" "$HOME/.cache" "$HOME/.config"
  if [ -r "$state/locations" ]; then cat -- "$state/locations"; fi
}

has_local_data() {
  if [ -d "$state" ]; then return 0; fi
  for base in "$HOME/.local/share" "$HOME/.cache" "$HOME/.config"; do
    if [ -e "$base/$app_id" ] || [ -d "$base/arcade/workspace" ]; then return 0; fi
  done
  [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus" ]
}

stop_arcade() {
  for entry in /proc/[0-9]*/exe; do
    target=$(readlink -- "$entry") || continue
    [ "$target" = /usr/lib/arcade/arcade ] || continue
    pid=${entry#/proc/}
    kill -TERM "${pid%/exe}" 2>/dev/null || continue
    for attempt in 1 2 3 4 5; do
      [ "$(readlink -- "$entry" 2>/dev/null || :)" = "$target" ] || break
      sleep 0.2
    done
    if [ "$(readlink -- "$entry" 2>/dev/null || :)" = "$target" ]; then
      printf '%s\n' 'ARCAde sigue abierto; cerralo antes de limpiar sus datos.' >&2
      return 1
    fi
  done
}

clear_keyring() {
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
    runtime=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
    if [ -S "$runtime/bus" ]; then
      export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus"
    else
      return 1
    fi
  fi
  timeout 5s secret-tool clear account "$app_id.secureStorage" >/dev/null 2>&1 || :
  matches=$(timeout 5s gdbus call --session --dest org.freedesktop.secrets \
    --object-path /org/freedesktop/secrets --method org.freedesktop.Secret.Service.SearchItems \
    "{'account': '$app_id.secureStorage'}" 2>/dev/null) || return 1
  [ "$matches" = '(@ao [], @ao [])' ]
}

clean() {
  stop_arcade || return 1
  locations | sort -u | while IFS= read -r base; do
    case "$base" in /*) ;; *) continue ;; esac
    rm -rf -- "${base%/}/$app_id" || exit 1
    # Older Flutter builds used the executable name for the workspace.
    if [ ! -L "${base%/}/arcade" ] && [ -d "${base%/}/arcade/workspace" ]; then
      rm -rf -- "${base%/}/arcade/workspace" || exit 1
      rmdir -- "${base%/}/arcade" 2>/dev/null || :
    fi
  done || return 1
  {
    printf '%s\n' /tmp "${TMPDIR:-/tmp}"
    if [ -r "$state/locations" ]; then cat -- "$state/locations"; fi
  } | sort -u | while IFS= read -r base; do
    case "$base" in /*) ;; *) continue ;; esac
    [ -d "$base" ] || continue
    find -P "$base" -maxdepth 1 -type d -uid "$(id -u)" \
      \( -name 'arcade-pdf-*' -o -name 'arcade-arca-*' \) \
      -exec rm -rf -- {} + || exit 1
  done || return 1
  if ! clear_keyring; then
    printf '%s\n' 'No se pudo confirmar el borrado del llavero. Abrí la sesión y desbloquealo para borrar la entrada ARCAde.' >&2
    return 1
  fi
  rm -rf -- "$state"
}

# Keep all filesystem and keyring operations in the account that owns them.
if [ "$(id -u)" -eq 0 ]; then
  printf '%s\n' 'La limpieza de ARCAde debe ejecutarse como el usuario de la sesión.' >&2
  exit 1
fi
case "${1:-}" in
  --remember) remember ;;
  --has-local-data) has_local_data ;;
  --clear) clean ;;
  *) exit 2 ;;
esac
