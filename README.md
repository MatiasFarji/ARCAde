# ARCAde

[![Windows](https://img.shields.io/badge/Windows-x64%20%7C%20ARM64-2563eb)](#instalación)
[![macOS](https://img.shields.io/badge/macOS-Intel%20%7C%20Apple%20Silicon-374151)](#instalación)
[![Linux](https://img.shields.io/badge/Linux-x64%20%7C%20ARM64-b91c1c)](#instalación)
[![Android](https://img.shields.io/badge/Android-ARM%20%7C%20ARM64%20%7C%20x64-15803d)](#instalación)

Facturación electrónica argentina de código abierto. Emití comprobantes con ARCA, organizá clientes y productos en perfiles por CUIT y sincronizá los datos con tu propia cuenta de Google Drive.

[Descargar la última versión](https://github.com/MatiasFarji/ARCAde/releases/latest) · [Probar en modo demo](docs/demo.md) · [Documentación](#documentación)

## Instalación

Abrí la [última release de GitHub](https://github.com/MatiasFarji/ARCAde/releases/latest) y elegí el archivo de tu sistema y arquitectura en **Assets**.

| Sistema | Instalación |
| --- | --- |
| Windows | Ejecutá el instalador `.exe` y abrí ARCAde desde el menú Inicio. |
| macOS | Abrí el `.dmg` y arrastrá ARCAde a **Aplicaciones**. |
| Debian | Descargá el paquete `.deb` e instalalo con APT. |
| Arch y CentOS | Extraé el `.tar.gz` y ejecutá `arcade` desde el directorio del bundle. |
| Android | Abrí el `.apk` desde el dispositivo para instalarlo. |

**Debian.** Desde la carpeta de descarga, usá el nombre del paquete que bajaste.

```sh
paquete='nombre-del-paquete.deb'
sudo apt install "./$paquete"
```

## Primeros pasos

1. Para probar sin credenciales reales, activá **Configuración → Modo demo** y seguí la [guía de demostración](docs/demo.md).
2. Para emitir comprobantes reales, vinculá tu cuenta de Google Drive, creá o abrí el perfil de tu CUIT y configurá el certificado de ARCA y el punto de venta.

## Capturas

### Comprobantes

![Lista de comprobantes en modo demo](docs/capturas/lista-de-comprobantes.png)

### Configuración

![Configuración general con Google Drive simulado](docs/capturas/configuracion-general.png)

### Configurar ARCA

![Diálogo de configuración de ARCA con un certificado de demostración](docs/capturas/configuracion-arca.png)

## Dónde se guardan los datos

ARCAde se ejecuta en tu dispositivo y funciona sin un servidor de ARCAde. Mantiene datos de trabajo locales y usa tu propia cuenta de Google Drive como único almacenamiento remoto para sincronizar y respaldar los datos. Los archivos de la app se guardan en el espacio privado `appDataFolder` de tu cuenta. Las credenciales y el material del certificado se guardan localmente en el almacén seguro del sistema. Para emitir comprobantes reales, la app se comunica con los servicios de ARCA.

## Documentación

- [Política de privacidad](docs/privacidad.md)
- [Usar el modo demo](docs/demo.md)
- [Preparar el entorno y compilar por plataforma](compilers/README.md)

La vinculación por QR sigue la rotación de [whatsmeow](https://github.com/tulir/whatsmeow/blob/main/qrchan.go). Con seis referencias, ARCAde muestra la primera durante 60 segundos y las siguientes durante 20 cada una. En pruebas, el primer QR funcionó después de los 65 segundos y falló a los 140, mientras que el sexto funcionó a los 140 en otra sesión. Al agotarse la tanda, ARCAde cierra la conexión. La flecha de renovación abre otra para solicitar referencias nuevas.

## Mantenimiento

ARCAde es un proyecto independiente, mantenido según disponibilidad. No se garantizan plazos de respuesta, actualizaciones ni compatibilidad futura con los servicios de ARCA o Google Drive.

## Licencia

El código se distribuye bajo la [GNU General Public License v3](LICENSE) (`GPL-3.0-only`). Los componentes de terceros conservan sus propias licencias.
