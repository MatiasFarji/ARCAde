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

require_homebrew() {
  if ! command -v brew >/dev/null 2>&1; then
    local brew_dir
    for brew_dir in /opt/homebrew/bin /usr/local/bin; do
      if [[ -x "$brew_dir/brew" ]]; then
        export PATH="$brew_dir:$PATH"
        return 0
      fi
    done
    echo "Instalá Homebrew desde https://brew.sh/ y volvé a ejecutar el setup." >&2
    return 1
  fi
}

if [[ "$(uname -s)" != Darwin ]]; then
  echo "Ejecutá este setup en macOS." >&2
  exit 1
fi

setup_apple_macos() {
  if ! command -v pod >/dev/null 2>&1; then
    require_homebrew && brew install cocoapods || return 1
  fi
  pod --version || return 1

  local developer_dir
  developer_dir="$(xcode-select -p 2>/dev/null || true)"
  if [[ ! -x "$developer_dir/usr/bin/xcodebuild" ]]; then
    developer_dir="/Applications/Xcode.app/Contents/Developer"
    if [[ ! -x "$developer_dir/usr/bin/xcodebuild" ]]; then
      local xcode_url='https://apps.apple.com/app/xcode/id497799835?mt=12'
      if [[ -t 0 ]]; then
        open -a 'App Store' "$xcode_url" || open "$xcode_url" || true
      fi
      echo "Elegí Obtener o Instalar en App Store. Cuando termine, volvé a ejecutar setup.sh." >&2
      printf '%s\n' "$xcode_url" >&2
      return 1
    fi
    sudo xcode-select --switch "$developer_dir" || return 1
  fi

  if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1 ||
    ! xcrun simctl help >/dev/null 2>&1; then
    echo "Completando la instalación de componentes de Xcode…"
    sudo xcodebuild -runFirstLaunch || return 1
  fi
  xcodebuild -version || return 1
  xcrun simctl help >/dev/null || return 1
  xcrun --sdk macosx --show-sdk-path
}

setup_flutter_host "$@"
setup_apple_macos
flutter --no-version-check doctor -v
