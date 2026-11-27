# Cliente fiscal de ARCAde

El paquete implementa el transporte SOAP 1.1 en Dart y define los mensajes de entrada y salida de los cinco servicios que cubre NeoFactura. La referencia descargada para la revisión fue el commit `6b460c6` de NeoFactura. Las definiciones se generaron con los WSDL de homologación que publica ARCA. El servicio de Constancia de Inscripción usa el identificador actual `ws_sr_constancia_inscripcion` para pedir el ticket de WSAA.

| Servicio | Operaciones SOAP | WSDL de homologación |
| --- | ---: | --- |
| WSAA | 1 | [`wsaa-official.wsdl`](https://wsaahomo.afip.gov.ar/ws/services/LoginCms?wsdl) |
| WSFEv1 | 22 | [`wsfe-official.wsdl`](https://wswhomo.afip.gov.ar/wsfev1/service.asmx?WSDL) |
| WSFEXv1 | 19 | [`wsfex-official.wsdl`](https://wswhomo.afip.gov.ar/wsfexv1/service.asmx?WSDL) |
| Constancia de Inscripción | 5 | [`padronA5-official.wsdl`](https://awshomo.afip.gov.ar/sr-padron/webservices/personaServiceA5?wsdl) |
| Padrón Alcance 13 | 4 | [`padronA13-official.wsdl`](https://awshomo.afip.gov.ar/sr-padron/webservices/personaServiceA13?wsdl) |

[NeoFactura](https://github.com/mgesuitti/neofactura) · [Catálogo de ARCA](https://www.arca.gob.ar/ws/documentacion/catalogo.asp)

`ArcaSoapClient.call` serializa las solicitudes según el esquema generado. `WsaaClient` obtiene y reutiliza tickets en memoria por servicio. `WsfeClient` implementa la consulta del último número y la recuperación de un comprobante. Sus demás operaciones y las de `WsfexClient` se exponen mediante `call`. `ArcaPadronClient` busca por DNI en Alcance 13, devuelve todas las coincidencias y consulta la Constancia de Inscripción por CUIT.

## Prueba aislada de homologación

Desde `packages/arca_client`, verificá primero la conectividad sin credenciales.

```sh
dart run arca_client:homologation --dummy
```

Para probar la firma CMS, pedir un ticket y consultar el último número, usá un certificado de homologación autorizado para `wsfe` mediante WSASS. Guardá el certificado y la clave fuera del repositorio. La prueba lee estas variables del entorno.

| Variable | Valor |
| --- | --- |
| `ARCADE_ARCA_TEST_CERT` | Ruta al certificado PEM |
| `ARCADE_ARCA_TEST_KEY` | Ruta a la clave privada PEM |
| `ARCADE_ARCA_TEST_CUIT` | CUIT representado de 11 dígitos |
| `ARCADE_ARCA_TEST_POINT_OF_SALE` | Punto de venta de homologación |
| `ARCADE_ARCA_TEST_DOCUMENT_TYPE` | Código de tipo de comprobante |
| `ARCADE_ARCA_TEST_KEY_PASSPHRASE` | Contraseña, solo si el PEM está cifrado |
| `ARCADE_OPENSSL` | Ruta al ejecutable si `openssl` no está en el PATH o no admite `cms` |

```sh
dart run arca_client:homologation
```

El ejecutable usa homologación y solo hace una consulta de numeración. La interfaz de ARCAde sigue usando el simulador para la emisión. Los tickets del ejecutable se mantienen en memoria. [WSAA](https://www.arca.gob.ar/ws/documentacion/wsaa.asp) · [Firma CMS](https://docs.openssl.org/master/man1/openssl-cms/)

## Certificado de producción desde ARCAde

En escritorio, ARCAde pide vincular Google Drive primero. Verifica el certificado local y, si hace falta, busca un respaldo válido en Drive. Comprueba la cadena de producción, la vigencia, el CUIT, el alias y la correspondencia entre la clave y el certificado. La revocación y el acceso efectivo a `wsfe` se comprueban al usar el servicio de ARCA.

Si no encuentra un certificado válido, **Configuración → Certificado de ARCA** ofrece el alta con CUIT y clave fiscal. El cliente Dart genera una clave RSA cifrada y un CSR, usa el Administrador de Certificados Digitales y verifica el PEM emitido. Si el alias `arcade` ya existe, agrega un certificado. Los certificados previos conservan su vigencia. Después de guardar el certificado, ARCAde usa la misma sesión del portal para autorizar Padrón A13 y Facturación Electrónica al computador fiscal `arcade`. Si ARCA no confirma la relación, podés revisarla desde **Autorizar servicios** en Configuración.

ARCAde guarda `arcade.key`, `arcade.csr`, `arcade.pem` y `passphrase.txt` en la carpeta `certs/` de ARCAde en el espacio oculto `appDataFolder` de Drive, agrupados por versión. En el equipo usa Keychain en macOS, Secret Service en Linux y almacenamiento cifrado protegido por Credential Manager en Windows. La generación del CSR, la validación y la firma de la app operan en memoria en Android, macOS, Windows y Linux. La clave fiscal se usa durante la sesión del trámite. Si falla la copia a Drive después del alta, el reintento recupera el PEM y la clave pendientes del almacén seguro. Si ARCA exige una verificación adicional, el trámite se detiene. Las relaciones de un certificado existente se pueden consultar en el portal de ARCA.

En Linux la app carga `libcrypto.so.3` del sistema. El ejecutable de homologación sigue admitiendo `ARCADE_OPENSSL`. [Alta y renovación en ARCA](https://www.arca.gob.ar/ws/WSAA/WSAA.ObtenerCertificado.pdf)

## Regenerar los contratos

Guardá los cinco WSDL con los nombres indicados en la tabla. Desde la raíz del proyecto, ejecutá:

```sh
python3 packages/arca_client/tool/generate_contracts.py /ruta/a/los/wsdl
dart format packages/arca_client/lib/src/soap_contracts.g.dart
```
