---
title: Política de privacidad de ARCAde
description: Datos a los que accede ARCAde, finalidades, almacenamiento, destinatarios, conservación y eliminación.
---

# Política de privacidad de ARCAde

ARCAde es una aplicación independiente de facturación electrónica. Esta política explica qué datos usa, para qué los usa, dónde se almacenan y cómo podés eliminar el acceso. La aplicación se ejecuta en tu dispositivo y el proyecto no opera un servidor para almacenar los datos de tu cuenta de Google.

## Cuándo se solicitan los permisos

La página pública de ARCAde no requiere una cuenta para consultar esta política. Dentro de la aplicación, la pantalla de autorización de Google aparece al elegir vincular Drive o configurar Gmail. Cada autorización tiene una finalidad específica y se puede revocar desde la cuenta de Google.

## Google Drive

Cuando vinculás Drive, ARCAde accede al identificador de tu cuenta, al nombre y a la dirección de correo que Google proporciona para identificar y mostrar la cuenta vinculada. Con el permiso `https://www.googleapis.com/auth/drive.appdata`, ARCAde crea, lee, actualiza y elimina sus propios archivos en el espacio privado `appDataFolder` de esa cuenta. El permiso se limita al espacio de la aplicación y no le da acceso a tus archivos personales de Mi unidad.

Ese espacio puede contener configuraciones y verificadores de perfil, datos de facturación como CUIT, clientes, productos, plantillas y comprobantes, y respaldos del material de ARCA que permiten restaurar la configuración, como el certificado, la clave privada y su frase de protección. ARCAde usa esos datos para identificar tu cuenta, abrir tus perfiles, sincronizar los cambios y recuperar respaldos. La aplicación mantiene copias de trabajo en el dispositivo para sus funciones locales.

Google Drive aloja estos archivos en la cuenta que autorizaste. El proyecto ARCAde no recibe una copia de esos archivos en un servidor propio. Drive devuelve los datos a la aplicación para abrir perfiles, sincronizar cambios y recuperar respaldos.

## Gmail

Vincular Gmail es opcional y requiere una autorización separada. Con el permiso `https://www.googleapis.com/auth/gmail.send`, ARCAde envía desde la cuenta autorizada el correo que confirmás. Gmail recibe la dirección del remitente y del destinatario, el asunto, el cuerpo y el comprobante PDF adjunto. El destinatario que elegiste recibe el mensaje. ARCAde no usa este permiso para leer el buzón, los mensajes recibidos ni los contactos.

La dirección de remitente que configuraste se conserva en el almacén seguro del dispositivo junto con la autorización de Gmail para futuros envíos. La autorización se elimina del dispositivo al desconectar Gmail. Desconectar Gmail no elimina correos ya enviados.

## Servicios externos y seguridad

Los tokens de acceso se usan para comunicarse con Google y los tokens de renovación se conservan en el almacén seguro del sistema. Los archivos de Drive se guardan en la cuenta que vinculaste. Para consultar datos fiscales, gestionar certificados o emitir comprobantes reales, ARCAde se comunica con ARCA y le envía los datos que requiere la operación. ARCAde también consulta GitHub para verificar si hay una actualización.

El proyecto no vende datos de Google ni los usa para publicidad. Su uso se limita a las funciones de la aplicación que se describen en esta política. El uso y la transferencia de información recibida de las API de Google se ajustan a los [requisitos de uso limitado de Google](https://developers.google.com/terms/api-services-user-data-policy). Los diagnósticos se consultan en el dispositivo. Si compartís un registro con el proyecto para reportar un problema, revisalo antes para evitar incluir credenciales o datos personales.

## Conservación, revocación y eliminación

Los archivos privados de ARCAde permanecen en Drive hasta que se eliminen de esa cuenta. La aplicación conserva datos de trabajo locales para poder usarlos entre sesiones. El plazo de conservación de los correos enviados depende de Gmail y de sus destinatarios.

- **Desvincular.** Desde Configuración podés desvincular Drive y desconectar Gmail en el dispositivo. Para revocar la autorización en Google, quitá el acceso de ARCAde desde las [conexiones de tu cuenta de Google](https://myaccount.google.com/connections).
- **Borrar datos de Drive.** Desvincular la cuenta no borra los respaldos en Drive. Para eliminarlos, abrí la configuración de Google Drive, buscá ARCAde en **Administrar aplicaciones** y elegí **Eliminar datos ocultos de aplicaciones**, si está disponible. Exportá antes los comprobantes y respaldos que quieras conservar.
- **Borrar datos locales.** Usá las opciones de administración de datos de la aplicación o eliminá sus datos locales mediante el sistema operativo. Los correos ya enviados quedan sujetos a la configuración de Gmail y al control de sus destinatarios. Los comprobantes ya emitidos quedan sujetos al registro de ARCA.

## Contacto

Para consultas sobre privacidad, usá el [repositorio oficial de ARCAde](https://github.com/MatiasFarji/ARCAde/issues). Los Issues son públicos. Evitá incluir credenciales, documentos fiscales o datos personales.
