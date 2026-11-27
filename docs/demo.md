# Usar el modo demo

El modo demo permite probar ARCAde con perfiles y comprobantes ficticios. Las autorizaciones de Google y las operaciones de ARCA se simulan, y los datos se guardan en un espacio local separado.

## Crear un perfil de prueba

1. Abrí **Configuración** y activá **Modo demo**.
2. Elegí **Vincular cuenta de Google**. En la página de autorización simulada, seleccioná `demo@example.invalid`, pulsá **Autorizar** y volvé a ARCAde.
3. Elegí **Nuevo perfil** e ingresá un CUIT de prueba con dígito verificador válido, por ejemplo `20000000044`. Elegí una contraseña de prueba si la app te la pide. ARCAde genera el mismo nombre ficticio cada vez que usás el mismo CUIT.

## Emitir un comprobante de prueba

1. Desde **Configuración**, iniciá la configuración del certificado de ARCA para el perfil demo. Completá los pasos simulados y elegí un punto de venta si la app lo solicita.
2. Abrí **Comprobantes → Nuevo comprobante** y completá los datos con un cliente y conceptos de prueba.
3. Guardá el borrador y probá la emisión simulada. El resultado queda en la demo y carece de validez fiscal.

Podés repetir el flujo con otros CUIT de prueba. Al desactivar **Modo demo**, volvés al espacio habitual. Si lo activás más adelante, tus perfiles y datos de prueba guardados vuelven a estar disponibles.

[Volver al README](../README.md)
