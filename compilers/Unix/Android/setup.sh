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

setup_android_macos() {
  local studio="${ARCADE_ANDROID_STUDIO_APP:-/Applications/Android Studio.app}"
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
  local sdkmanager="$sdk/cmdline-tools/latest/bin/sdkmanager" brew_prefix

  if [[ -z "${ARCADE_ANDROID_STUDIO_APP:-}" && ! -d "$studio" && -d "$HOME/Applications/Android Studio.app" ]]; then
    studio="$HOME/Applications/Android Studio.app"
  fi
  if [[ -n "${ARCADE_ANDROID_STUDIO_APP:-}" && ! -d "$studio" ]]; then
    printf 'No existe el Android Studio indicado en %s.\n' "$studio" >&2
    return 1
  fi
  if [[ ! -d "$studio" ]]; then
    require_homebrew && brew install --cask android-studio || return 1
  fi
  local java_home="$studio/Contents/jbr/Contents/Home"
  if [[ ! -x "$java_home/bin/java" ]]; then
    echo "No se encontró el JDK de Android Studio en $java_home." >&2
    return 1
  fi

  if [[ ! -x "$sdkmanager" ]]; then
    require_homebrew || return 1
    brew_prefix="$(brew --prefix)" || return 1
    sdkmanager="$brew_prefix/bin/sdkmanager"
    if [[ ! -x "$sdkmanager" ]]; then
      brew install --cask android-commandlinetools || return 1
    fi
  fi

  mkdir -p "$sdk" || return 1
  echo "Revisá las licencias del SDK de Android cuando aparezcan."
  JAVA_HOME="$java_home" "$sdkmanager" --sdk_root="$sdk" --licenses || return 1
  # Versiones de plataforma y NDK del proyecto generado por Flutter 3.50.
  JAVA_HOME="$java_home" "$sdkmanager" --sdk_root="$sdk" --install \
    'cmdline-tools;latest' 'platform-tools' 'platforms;android-36' \
    'build-tools;36.0.0' 'ndk;28.2.13676358' 'cmake;3.22.1'
}

setup_flutter_host "$@"
case "$(uname -s)" in
  Darwin) setup_android_macos ;;
  Linux) flutter --no-version-check doctor --android-licenses ;;
esac
flutter --no-version-check doctor -v
