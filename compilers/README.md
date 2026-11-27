# Compilar ARCAde

Ejecutá el script de tu sistema anfitrión con una arquitectura. Los scripts encuentran el código en `apps/arcade/` y guardan el release en `dist/<plataforma>/` tomando como referencia su propia ubicación. El nombre del archivo incluye la versión pública de `apps/arcade/pubspec.yaml`. Los scripts derivan de esa versión el identificador interno que usan Android y macOS.

| Destino | Ruta bajo `compilers/` | Arquitecturas | Salida |
| --- | --- | --- | --- |
| Android | `{Unix,Windows}/Android` | `arm64`, `arm`, `x64` | APK firmado |
| macOS (desde Mac) | `Unix/macOS` | `arm64`, `x64`, `universal` | DMG con la app |
| Windows (desde Windows) | `Windows/Windows` | `arm64`, `x64` | Instalador EXE |
| Windows (desde macOS con Parallels) | `Unix/Windows` | `arm64`, `x64`, `universal` | Instaladores EXE por arquitectura |
| Debian | `{Unix,Windows}/Linux/Debian` | `arm64`, `x64` | Paquete DEB |
| CentOS, Arch | `{Unix,Windows}/Linux/{CentOS,Arch}` | `arm64`, `x64` | TAR.GZ con el bundle |

Elegí `Unix` para macOS o Linux y `Windows` para PowerShell. El argumento siempre indica la arquitectura de destino. Los scripts resuelven las rutas desde su propia ubicación.

```sh
sh /ruta/a/ARCAde/compilers/Unix/Linux/Debian/build.sh x64
sh /ruta/a/ARCAde/compilers/Unix/Android/build.sh arm64
sh /ruta/a/ARCAde/compilers/Unix/macOS/build.sh universal
```

```powershell
& 'C:\ruta\a\ARCAde\compilers\Windows\Linux\Debian\build.ps1' arm64
& 'C:\ruta\a\ARCAde\compilers\Windows\Windows\build.ps1' x64
```

## Preparar el entorno

Ejecutá el setup del destino que vas a compilar. La preparación queda separada del build.

| Destino | Setup desde la raíz |
| --- | --- |
| Android en macOS o Linux | `sh compilers/Unix/Android/setup.sh` |
| macOS | `sh compilers/Unix/macOS/setup.sh` |
| Debian | `sh compilers/Unix/Linux/Debian/setup.sh` |
| Arch | `sh compilers/Unix/Linux/Arch/setup.sh` |
| CentOS | `sh compilers/Unix/Linux/CentOS/setup.sh` |
| Windows | `powershell.exe -ExecutionPolicy Bypass -File .\compilers\Windows\Windows\setup.ps1` |

Cada setup Unix incluye la preparación de su destino y reutiliza Flutter Stable o lo instala en `~/develop/flutter`. Podés indicar otra ruta con `ARCADE_FLUTTER_DIR` o pasar un archivo del SDK ya descargado como argumento. Abrí una terminal nueva o usá el `export` que imprime el script.

En macOS, el setup de Android prepara Android Studio y su SDK. En Linux, instalá el SDK y el JDK antes de ejecutar el setup de Android para revisar las licencias. En Windows, configurá Android Studio y su SDK si vas a compilar Android. Para builds Linux con Docker, prepará Docker y Buildx en el anfitrión. [Configurar el cliente OAuth](google-drive-oauth.md)

## Entornos de compilación

Instalá Dart y agregalo al PATH o definí `ARCADE_DART`. Para compilar localmente también necesitás Flutter en el PATH o indicado mediante `ARCADE_FLUTTER`.

- **Linux.** Si coinciden la distribución y la arquitectura, se usa el toolchain local. Para las demás combinaciones se usa Docker con Buildx en modo contenedores Linux. Docker Desktop admite la emulación. En un motor Linux que no tenga emulación habilitada, configurá QEMU/binfmt o un builder con un nodo de la arquitectura de destino. El contenedor usa Flutter 3.50.1 por defecto. Podés seleccionar otra versión con `ARCADE_FLUTTER_VERSION`. [Docker multiplataforma](https://docs.docker.com/build/building/multi-platform/)
- **Windows.** Instalá Flutter, Visual Studio con **Desktop development with C++** para la arquitectura solicitada e **Inno Setup 6.3 o posterior de la serie 6**. En una VM de Windows ARM64, seleccioná el componente **MSVC Build Tools for ARM64/ARM64EC** y ejecutá `.\compilers\Windows\Windows\build.ps1 arm64`. Copiá `apps/arcade/config/google-oauth-desktop.json` a la VM si falta. Si Inno Setup está en otra ubicación, indicá la ruta completa a `ISCC.exe` en `ARCADE_ISCC`. El instalador incluye el runtime redistribuible de Visual C++ y agrega ARCAde al menú Inicio del usuario actual. [Flutter para Windows](https://docs.flutter.dev/platform-integration/windows/setup) · [Inno Setup](https://jrsoftware.org/isdl.php)
- **macOS.** Ejecutá el script en un Mac con Xcode. Abrí el DMG, arrastrá ARCAde a Aplicaciones. Para distribuirlo fuera del equipo de desarrollo, firmá ARCAde y su asistente integrado con Developer ID y notarizá la imagen. [Distribución de software para macOS](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)
- **Android.** Se usa el Android SDK y un JDK compatibles con el anfitrión. `keytool` debe estar disponible vía `JAVA_HOME` o PATH.

### Windows desde macOS con Parallels

`setup.sh` instala Parallels Desktop mediante Homebrew si falta. Una vez habilitada la licencia de Parallels, el script puede crear la VM desde una plantilla registrada con Windows instalado. Consultá los nombres de las plantillas con `prlctl list -t`. Para aprovisionar desde la plantilla, ejecutá desde la raíz del repo:

```sh
export ARCADE_WINDOWS_TEMPLATE='Windows 11 ARM64'
./compilers/Unix/Windows/setup.sh
./compilers/Unix/Windows/build.sh arm64
```

Los scripts buscan primero la VM `ARCAde Windows` y después `Windows 11`. Si el setup crea una VM desde una plantilla, usa el nombre `ARCAde Windows`. Podés elegir otra VM con `ARCADE_WINDOWS_VM`. La carpeta compartida predeterminada es `dist/.windows-vm/` dentro del repo y se puede cambiar con `ARCADE_WINDOWS_SHARE`. Con la carpeta administrada por el setup, el script desactiva el reflejo del perfil y las carpetas predefinidas de macOS en la VM. Para usar una carpeta compartida ya configurada, indicá su ruta en Windows con `ARCADE_WINDOWS_GUEST_SHARE`.

`setup.sh` configura la carpeta compartida, solicita Parallels Tools si hace falta y ejecuta el setup de Flutter, Visual Studio e Inno Setup. Para ejecutarlo sin intervención, la plantilla tiene que estar preparada con Parallels Tools y una sesión de Windows disponible para el usuario de compilación con permisos de administrador. Windows puede pedir una confirmación o un reinicio durante la instalación de dependencias. Si se interrumpe, volvé a ejecutar `setup.sh`.

`build.sh` exporta el commit `HEAD`. Hacé commit de los cambios que quieras incluir. En una VM Windows ARM64 podés preparar y compilar los dos instaladores con:

```sh
./compilers/Unix/Windows/setup.sh universal
./compilers/Unix/Windows/build.sh universal
```

Si ya preparaste ARM64, alcanza con ejecutar `setup.sh x64` para agregar el SDK y el toolchain x64. Apagá la VM antes de volver a correr el setup si Parallels requiere que esté detenida. En Windows ARM64, Flutter x64 usa un SDK separado y ejecuta Dart bajo emulación. `build.sh universal` genera dos archivos EXE a partir del mismo commit. Los instaladores quedan en `dist/Windows/` en la Mac y en `%LOCALAPPDATA%\ARCAdeBuild\dist\Windows` dentro de la VM.

## Desinstalar en macOS

En la barra de menú de ARCAde, elegí **ARCAde → Desinstalar ARCAde…**. Tras confirmar, el asistente cierra la app, elimina los datos locales y las entradas del llavero de la cuenta actual, y mueve esa copia de ARCAde a la Papelera. Google Drive y los respaldos exportados se conservan. Arrastrar solo la app a la Papelera omite esa limpieza.

## Instalar y desinstalar en Debian

Desde `dist/Linux`, usá el archivo generado para tu arquitectura. Por ejemplo:

```sh
(
  set -e
  deb=$(mktemp /tmp/arcade-XXXXXX.deb)
  trap 'rm -f -- "$deb"' EXIT
  cp -- ./ARCAde-0.1.0-linux-debian-x64.deb "$deb"
  chmod 0644 "$deb"
  sudo apt install "$deb"
)
```

La copia temporal permite que `_apt` lea el paquete incluso desde una carpeta personal privada. Conserva el aislamiento de APT. [Comprobación de acceso de APT](https://sources.debian.org/src/apt/3.0.3/apt-pkg/acquire.cc)

El paquete instala el comando `arcade`, la entrada **ARCAde** en el menú de aplicaciones. Al desinstalar, APT retira esos archivos y limpia los datos administrados por ARCAde en las cuentas locales, incluidos borradores pendientes y copias de comprobantes. Los archivos de Google Drive y los respaldos que exportaste se conservan. Una actualización conserva los datos locales.

```sh
sudo apt remove arcade
```

Para borrar también la entrada de ARCAde del llavero, desinstalá desde una sesión con el llavero desbloqueado. Si APT informa que quedó pendiente para un usuario, ese usuario puede borrar solo la entrada de ARCAde al iniciar sesión y desbloquear su llavero:

```sh
secret-tool clear account com.example.arcade.secureStorage
```

## OpenSSL en Linux

ARCAde usa `libcrypto.so.3` del sistema. En Debian 12 la provee `libssl3` y en Debian 13, `libssl3t64`. En CentOS Stream 9 corresponde a `openssl-libs` y en Arch, a `openssl`. Si falta en el equipo de destino, instalá el paquete de su distribución. Flutter no compila ni empaqueta OpenSSL.

## Firma de Android

La primera compilación crea `dev_keys/arcade.p12` y `dev_keys/password.txt` junto al script de Android que ejecutes. Ambos archivos se excluyen de Git. En el mismo checkout, el otro script de Android reutiliza ese par si su carpeta local está vacía. En otro equipo o checkout, copiá el par original de forma privada a la carpeta `dev_keys/` antes de compilar, para que todas las actualizaciones usen el mismo certificado. Incrementá la versión en `apps/arcade/pubspec.yaml` antes de publicar una actualización. Para builds de distribución, `ARCADE_REQUIRE_SIGNING=1` exige que ya exista el par de firma de Android.

Android instala `com.mattkingst.arcade` como aplicación nueva frente a los APK anteriores de `com.example.arcade`. Las instalaciones pueden coexistir y cada una tiene su almacenamiento local.
