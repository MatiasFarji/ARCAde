#!/usr/bin/env bash
[ -n "${BASH_VERSION:-}" ] || exec bash "$0" "$@"
set -euo pipefail

# Instalación y configuración de Flutter.
setup_flutter() {
  local archive_extension="$1" shell_profile="$2"
  shift 2
  local archive="${1:-}"
  local sdk_dir="${ARCADE_FLUTTER_DIR:-$HOME/develop/flutter}" sdk_parent staging version
  local path_line profile_dir
  case "$sdk_dir" in
    /*) ;;
    *) sdk_dir="$PWD/$sdk_dir" ;;
  esac
  sdk_parent="$(dirname -- "$sdk_dir")"

  if (( $# > 1 )); then
    echo "Pasá como máximo una ruta al archivo oficial de Flutter Stable." >&2
    return 1
  fi

  if ! command -v flutter >/dev/null 2>&1; then
    if [[ ! -x "$sdk_dir/bin/flutter" ]]; then
      if [[ -e "$sdk_dir" || -L "$sdk_dir" ]]; then
        printf 'Ya existe %s. Revisá esa instalación antes de continuar.\n' "$sdk_dir" >&2
        return 1
      fi
      if [[ -n "$archive" && ( ! -f "$archive" || "$archive" != *."$archive_extension" ) ]]; then
        printf 'El archivo indicado debe existir y tener extensión .%s.\n' "$archive_extension" >&2
        return 1
      fi

      (
        mkdir -p "$sdk_parent"
        staging="$(mktemp -d "$sdk_parent/.arcade-flutter.XXXXXXXX")"
        trap 'rm -rf -- "$staging"' EXIT
        if [[ -z "$archive" ]]; then
          echo "Descargando Flutter estable desde el repositorio oficial…"
          git clone --branch stable --depth 1 https://github.com/flutter/flutter.git "$staging/flutter"
        else
          case "$archive_extension" in
            zip) unzip -q "$archive" -d "$staging" ;;
            tar.xz) tar -xf "$archive" -C "$staging" ;;
          esac
        fi
        if [[ ! -x "$staging/flutter/bin/flutter" ]]; then
          echo "El archivo no contiene el SDK esperado de Flutter." >&2
          exit 1
        fi
        mv "$staging/flutter" "$sdk_dir"
      )
    fi

    export PATH="$sdk_dir/bin:$PATH"
    if [[ "$sdk_dir" == "$HOME/develop/flutter" ]]; then
      path_line='export PATH="$HOME/develop/flutter/bin:$PATH"'
    else
      printf -v path_line 'export PATH=%q:"$PATH"' "$sdk_dir/bin"
    fi
  fi

  version="$(flutter --no-version-check --version)"
  printf '%s\n' "$version"
  if ! printf '%s\n' "$version" | grep -Eq 'channel stable([[:space:]]|$)'; then
    echo "Seleccioná un SDK Flutter del canal estable y volvé a ejecutar el script." >&2
    return 1
  fi
  if [[ -n "${path_line:-}" ]]; then
    profile_dir="$(dirname -- "$shell_profile")"
    if [[ -f "$shell_profile" ]] && grep -Fqx -- "$path_line" "$shell_profile"; then
      printf 'Flutter ya está configurado en %s.\n' "$shell_profile"
    elif { [[ -w "$shell_profile" ]] || [[ ! -e "$shell_profile" && -w "$profile_dir" ]]; } &&
      printf '\n%s\n' "$path_line" >> "$shell_profile"; then
      printf 'Flutter agregado al PATH en %s.\n' "$shell_profile"
    else
      printf 'Para conservar Flutter en otras terminales, agregá esta línea a %s:\n%s\n' \
        "$shell_profile" "$path_line"
    fi
    printf 'Para activarlo en esta terminal: %s\n' "$path_line"
  fi
}

setup_flutter_host() {
  if (( $# > 1 )) || [[ "${1:-}" == -* ]]; then
    printf 'Uso: sh %s [archivo-del-sdk]\n' "$0" >&2
    return 2
  fi

  case "$(uname -s)" in
    Darwin)
      if ! git --version >/dev/null 2>&1; then
        echo "Ejecutá xcode-select --install y volvé a correr el setup." >&2
        return 1
      fi
      setup_flutter zip "${ZDOTDIR:-$HOME}/.zprofile" "$@"
      ;;
    Linux)
      setup_flutter tar.xz "$HOME/.bashrc" "$@"
      ;;
    *) echo "Este setup admite macOS y Linux." >&2; return 1 ;;
  esac
}

if (( $# > 1 )) || [[ "${1:-}" == -* ]]; then
  printf 'Uso: sh compilers/Unix/Linux/%s/setup.sh [archivo-del-sdk]\n' "Debian" >&2
  exit 2
fi
if [[ "$(uname -s)" != Linux ]]; then
  echo "Ejecutá este setup en Linux. Para compilar desde otro sistema usá Docker Buildx." >&2
  exit 1
fi

ID=
. /etc/os-release
case "$ID" in
  debian|ubuntu) ;;
  *)
    printf 'Este setup prepara %s. Para compilar desde otro sistema usá Docker Buildx.\n' "Debian" >&2
    exit 1
    ;;
esac

missing=false
for dependency in git curl unzip xz zip clang++ cmake ninja pkg-config; do
  command -v "$dependency" >/dev/null 2>&1 || missing=true
done
if [[ "$missing" == true ]] || ! pkg-config --exists gtk+-3.0 libsecret-1; then
  elevate=()
  if (( EUID != 0 )); then
    elevate=(sudo)
  fi
    "${elevate[@]}" apt-get update
    "${elevate[@]}" apt-get install ca-certificates clang cmake curl git libglu1-mesa libgtk-3-dev libsecret-1-dev libstdc++-12-dev ninja-build pkg-config unzip xz-utils zip
fi

setup_flutter_host "$@"
flutter --no-version-check doctor -v
