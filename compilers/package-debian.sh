#!/bin/sh
set -eu

if [ "$#" -ne 4 ]; then
  printf '%s\n' 'Uso: package-debian.sh bundle salida.deb versión arquitectura' >&2
  exit 2
fi

bundle=$1
output=$2
version=$3
case "$4" in
  x64) architecture=amd64 ;;
  arm64) architecture=arm64 ;;
  *) printf '%s\n' 'La arquitectura de Debian debe ser x64 o arm64.' >&2; exit 2 ;;
esac
command -v dpkg-deb >/dev/null 2>&1 || {
  printf '%s\n' 'Instalá dpkg para empaquetar ARCAde en Debian.' >&2
  exit 1
}
if [ ! -x "$bundle/arcade" ] || [ ! -d "$bundle/data" ] || [ ! -d "$bundle/lib" ]; then
  printf '%s\n' 'El bundle de Linux está incompleto.' >&2
  exit 1
fi

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
root=$(mktemp -d "${TMPDIR:-/tmp}/arcade-deb.XXXXXX")
trap 'rm -rf -- "$root"' EXIT
install -d "$root/DEBIAN" "$root/usr/bin" "$root/usr/lib/arcade" \
  "$root/usr/share/applications"
cp -a -- "$bundle/arcade" "$bundle/data" "$bundle/lib" "$root/usr/lib/arcade/"
install -m 644 "$script_dir/debian/arcade.desktop" \
  "$root/usr/share/applications/com.mattkingst.arcade.desktop"
install -m 755 "$script_dir/debian/prerm" "$root/DEBIAN/prerm"
install -m 755 "$script_dir/debian/local-data.sh" "$root/usr/lib/arcade/local-data.sh"
for size in 48 64 256 512; do
  icon=arcade-$size.png
  if [ "$size" = 512 ]; then
    icon=arcade.png
  fi
  icon_dir="$root/usr/share/icons/hicolor/${size}x${size}/apps"
  install -d "$icon_dir"
  install -m 644 "$script_dir/debian/$icon" "$icon_dir/com.mattkingst.arcade.png"
done

cat > "$root/usr/bin/arcade" <<'LAUNCHER'
#!/bin/sh
if [ "$#" -eq 1 ] && [ "$1" = --clear-local-data ]; then
  exec /usr/lib/arcade/local-data.sh --clear
fi
/usr/lib/arcade/local-data.sh --remember
exec /usr/lib/arcade/arcade "$@"
LAUNCHER
chmod 755 "$root/usr/bin/arcade"

cat > "$root/DEBIAN/control" <<CONTROL
Package: arcade
Version: $version
Section: office
Priority: optional
Architecture: $architecture
Maintainer: ARCAde
Depends: libc6 (>= 2.36), libstdc++6, libgtk-3-0t64 | libgtk-3-0, libsecret-1-0, libsecret-tools, libglib2.0-bin, libssl3t64 | libssl3, ca-certificates, desktop-file-utils
Recommends: gnome-keyring
Homepage: https://github.com/MatiasFarji/ARCAde
Description: Facturador argentino de escritorio
 Emite comprobantes de ARCA y sincroniza los datos con Google Drive.
CONTROL

dpkg-deb -Zxz --root-owner-group --build "$root" "$output"
