---
title: Política de privacidad de ARCAde
description: Datos de Google a los que accede ARCAde, cómo los usa y los protege, y cómo revocar el acceso o borrar los datos.
---

# Política de privacidad de ARCAde

ARCAde es una aplicación independiente de facturación electrónica que se ejecuta en tu dispositivo. Podés consultar esta política sin iniciar sesión. El proyecto ARCAde no almacena los datos de tu cuenta de Google en servidores propios.

## Datos de Google a los que accede ARCAde

- **Google Drive.** Cuando elegís vincular Drive, ARCAde consulta el identificador de cuenta de Drive, el nombre visible y la dirección de correo electrónico que Google proporciona. Con el único permiso de Drive que solicita, `https://www.googleapis.com/auth/drive.appdata`, la aplicación puede crear, leer, actualizar y eliminar sus propios archivos en el espacio reservado `appDataFolder`. Este permiso excluye tus archivos personales de Mi unidad y los archivos de otras aplicaciones. [Espacio de datos de aplicaciones de Google Drive](https://developers.google.com/workspace/drive/api/guides/appdata).
- **Gmail.** Es opcional y tiene una autorización independiente. El permiso `https://www.googleapis.com/auth/gmail.send` permite enviar correos en tu nombre. ARCAde lo usa únicamente para enviar comprobantes cuando confirmás explícitamente el envío en la aplicación. La app no lee el buzón, los mensajes recibidos ni los contactos de Google. [Permisos de la API de Gmail](https://developers.google.com/workspace/gmail/api/auth/scopes).

## Cómo usa y comparte esos datos

- **Identificar la cuenta y sincronizar el perfil.** ARCAde usa el identificador para reconocer tu cuenta de Drive y el correo electrónico o, si no está disponible, el nombre visible para mostrar qué cuenta está vinculada. Lee y escribe sus archivos de Drive para abrir perfiles, sincronizar cambios entre tus dispositivos y restaurar respaldos.
- **Enviar comprobantes por Gmail.** Cuando confirmás un envío, ARCAde entrega a Gmail la dirección del remitente, la dirección del destinatario, el asunto, el cuerpo y el PDF adjunto. Gmail entrega el mensaje al destinatario que elegiste. Vincular Gmail por sí solo no inicia ningún envío.
- **Almacenar datos de facturación y conexiones.** ARCAde conserva datos de trabajo en el dispositivo y sincroniza los datos del perfil en el espacio reservado de Drive. Ese espacio puede contener CUIT, clientes, productos, plantillas, comprobantes y configuración. También puede contener el material de conexión a ARCA, incluido el certificado, la clave privada y su frase de protección, y los datos de vinculación de WhatsApp, incluido el identificador del dispositivo vinculado y sus credenciales de sesión.
- **Operar con servicios externos.** Para consultar datos fiscales, gestionar certificados o emitir comprobantes, ARCAde envía a ARCA los datos necesarios para la operación. Si vinculás WhatsApp y confirmás un envío, se usa WhatsApp para entregar el mensaje y el PDF al destinatario que elegiste. La aplicación consulta GitHub para verificar si hay actualizaciones.
- **Uso limitado.** ARCAde no vende datos de Google ni los usa para publicidad. Su uso y transferencia se limitan a las funciones descritas en esta política y se ajustan a los [requisitos de uso limitado de Google](https://developers.google.com/terms/api-services-user-data-policy).

## Cómo se protegen los datos

- **En tránsito.** ARCAde se conecta a las API de Google mediante HTTPS. Las autorizaciones de Drive y Gmail usan OAuth 2.0 y se conceden por separado. Ingresás la contraseña de Google en la pantalla de Google y ARCAde no la recibe ni la guarda.
- **En el dispositivo.** El almacén seguro del sistema protege los tokens de renovación de Google, la dirección remitente configurada, el material del certificado de ARCA y las credenciales de vinculación de WhatsApp. Las copias locales de trabajo, como los archivos de facturación, se guardan en el almacenamiento de ARCAde y dependen de los controles de acceso del dispositivo.
- **En Google Drive.** Google cifra los archivos de Drive en tránsito y en reposo. El acceso desde aplicaciones a los archivos de `appDataFolder` está limitado a ARCAde. Google oculta ese espacio de Mi unidad y no permite compartir sus archivos mediante Drive. Estas protecciones corresponden a Google Drive y a su control de acceso. ARCAde no aplica cifrado de extremo a extremo a todo el respaldo de Drive. [Cifrado en Google Drive](https://support.google.com/drive/answer/10519333?hl=es). [Restricciones de appDataFolder](https://developers.google.com/workspace/drive/api/guides/appdata).
- **Copias que compartís.** Las exportaciones guardadas fuera de ARCAde y los documentos que enviás quedan sujetos a los permisos del lugar donde los guardes y de los servicios y destinatarios que elijas. Autorizá solo la aplicación oficial de ARCAde para acceder a su espacio de Drive y evitá compartir credenciales, respaldos o registros de diagnóstico con personas o aplicaciones que no sean de tu confianza.

## Conservación, revocación y eliminación

Los datos del perfil se conservan en tu dispositivo y en Drive hasta que los elimines. Los correos enviados quedan sujetos a la configuración de Gmail y al control de sus destinatarios. Los comprobantes emitidos quedan sujetos al registro de ARCA.

- **Desvincular servicios.** Desde Configuración podés desvincular Drive, desconectar Gmail o desvincular el dispositivo de WhatsApp. Desconectar Gmail elimina la autorización guardada en el dispositivo. Para revocar el acceso en Google, quitá ARCAde de las [conexiones de tu cuenta de Google](https://myaccount.google.com/connections).
- **Borrar datos de Drive.** Desvincular la cuenta desde ARCAde no borra el respaldo. En Google Drive, buscá ARCAde en **Administrar aplicaciones** y elegí **Eliminar datos ocultos de aplicaciones**, si está disponible. Antes podés exportar los comprobantes y respaldos que quieras conservar.

> **Advertencia de pérdida permanente.** Elegir **Eliminar datos ocultos de aplicaciones** borra el único respaldo en la nube que ARCAde mantiene de las facturas y demás comprobantes asociados. Si también borrás o perdés las copias de tus dispositivos y no guardaste una exportación, **no vas a poder recuperar los comprobantes completos**. ARCA (ex AFIP) conserva los datos de autorización fiscal, pero el servicio que usa ARCAde no guarda el detalle de los ítems necesario para reconstruir las facturas. **Exportá y guardá un respaldo en otro lugar antes de borrar los datos.** [Documentación de facturación electrónica de ARCA](https://www.arca.gob.ar/ws/documentacion/ws-factura-electronica.asp).

- **Borrar datos locales.** Usá las opciones de administración de datos de ARCAde o eliminá los datos de la aplicación mediante el sistema operativo. Revocar un permiso o borrar datos locales no retira mensajes ya entregados.

## Contacto

Para consultas sobre privacidad, usá el [repositorio oficial de ARCAde](https://github.com/MatiasFarji/ARCAde/issues). Los Issues son públicos. Evitá incluir credenciales, documentos fiscales o datos personales.
