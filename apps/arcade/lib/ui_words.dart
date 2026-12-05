import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

// UI strings share one table. Fiscal and PDF templates keep their own wording.
const _translations = <String, Map<String, String>>{
  'en': {
    'Datos de emisión': 'Billing details',
    'Revisá los datos y continuá con la emisión.':
        'Review the details and continue to issuance.',
    'Elegí la condición del receptor.': 'Choose the recipient’s VAT status.',
    'Faltan datos fiscales de la factura original.':
        'Tax details are missing from the original invoice.',
    'Faltan los períodos de la factura original.':
        'Billing periods are missing from the original invoice.',
    'Reintentar': 'Retry',
    'Renovar QR': 'Refresh QR code',
    'Renovando QR…': 'Refreshing QR code…',
    'Seleccioná los comprobantes que querés exportar y tocá Confirmar.':
        'Select the invoices you want to export and tap Confirm.',
    'Seleccioná los comprobantes que querés enviar y tocá Confirmar.':
        'Select the invoices you want to send and tap Confirm.',
    'Creá un borrador de ejemplo y usá Simular emisión en Borradores.':
        'Create a sample draft and use Simulate issuance in Drafts.',
    'Configurar métodos de envío': 'Set up delivery methods',
    'Buscar': 'Search',
    'Estado': 'Status',
    'Guía de inicio': 'Getting started',
    '¿Cómo querés empezar?': 'How would you like to start?',
    'En modo demo practicás con datos de ejemplo y envíos simulados. En modo real configurás tus cuentas y podés recorrer la facturación sin emitir.': 'In demo mode, practice with sample data and simulated delivery. In live mode, set up your accounts and explore billing without issuing invoices.',
    'Modo real': 'Live mode',
    'Pausar la guía': 'Pause the guide',
    'Tocá ? en Configuración para reanudar la guía.':
        'Tap ? in Settings to resume the guide.',
    'Guía completada.': 'Guide complete.',
    'Vinculá Google Drive para guardar y sincronizar tus datos.':
        'Connect Google Drive to save and sync your data.',
    'Abrí el selector de perfiles y tocá + para crear un perfil.':
        'Open the profile menu and select + to create a profile.',
    'Configurá ARCA con tu CUIT y la clave fiscal que usás en la web.': 'Set up ARCA with your CUIT and the tax password you use on the website.',
    'Configurá Gmail y WhatsApp para enviar comprobantes desde ARCAde.':
        'Set up Gmail and WhatsApp to send invoices from ARCAde.',
    'Activá las estadísticas para sugerir clientes y productos a partir del historial de este perfil.': 'Enable statistics to get customer and product suggestions from this profile’s history.',
    'Elegí la frecuencia de sincronización con Google Drive. También podés sincronizar manualmente.': 'Choose how often to sync with Google Drive. You can also sync manually.',
    'Exportá un respaldo ZIP para guardar una copia del perfil o recuperarla después.': 'Export a ZIP backup to keep a copy of the profile or restore it later.',
    'Abrí un comprobante. Buscá por CUIT o nombre, o elegí Consumidor final sin identificar. Seleccioná un producto y revisá los datos de emisión.': 'Start an invoice. Search by CUIT or name, or choose Unidentified final consumer. Select a product and review the invoice details.',
    'Seleccioná dos clientes. Probá tocar dos veces una celda para copiarla dentro de su grupo y tres veces para copiarla a todos los grupos.': 'Select two customers. Double-tap a cell to copy it within its group, or triple-tap to copy it across all groups.',
    'Abrí WhatsApps y guardá una plantilla nueva.':
        'Open WhatsApp templates and save a new one.',
    'Tocá el ícono de WhatsApp, seleccioná un comprobante y probá el envío simulado.':
        'Tap the WhatsApp icon, select an invoice, and try simulated delivery.',
    'Abrí Exportar, elegí un formato y seleccioná un comprobante.':
        'Open Export, choose a format, and select an invoice.',
    'Practicar sin emitir': 'Practice without issuing',
    'Omitir recorrido': 'Skip overview',
    'Finalizar': 'Finish',
    'CUIT de ejemplo': 'Sample CUIT',
    'Buscá Mercado Libre por CUIT o BBVA por nombre y guardá los clientes para el lote.': 'Find Mercado Libre by CUIT and BBVA by name, then save both customers for the batch.',
    'Buscá por CUIT o nombre. También podés elegir Consumidor final sin identificar.': 'Search by CUIT or name. You can also choose Unidentified final consumer.',
    'Elegí un producto del catálogo o completá el concepto, la cantidad y el precio.': 'Choose a product from the catalog or enter a description, quantity, and price.',
    'Abrí los datos de emisión para ver el concepto Servicios y los períodos.': 'Open the invoice details to explore the Services option and billing periods.',
    'Usar este cliente': 'Use this customer',
    'Elegí Servicios para ver las fechas y los períodos de facturación.':
        'Choose Services to see dates and billing periods.',
    'Revisar emisión': 'Review invoice',
    'Revisar comprobante de práctica': 'Review practice invoice',
    'Terminar práctica': 'Finish practice',
    'Emitir comprobante de demostración': 'Issue demo invoice',
    'Se simulará el envío de los comprobantes seleccionados.':
        'Delivery of the selected invoices will be simulated.',
    'Simular envío': 'Simulate delivery',
    'Envío simulado': 'Simulated delivery',
    'Elegí un producto en la primera celda y probá el doble y el triple toque.': 'Choose a product in the first cell, then try double-tapping and triple-tapping.',
    'Tocá tres veces la celda para copiar su valor a todos los grupos.':
        'Triple-tap the cell to copy its value to all groups.',
    'Tocá dos veces la celda para copiar su valor dentro del grupo.':
        'Double-tap the cell to copy its value within the group.',
    'No se pudieron cargar los ejemplos de la demo.':
        'Could not load the demo examples.',
    'No se pudieron revisar las plantillas de WhatsApp.':
        'Could not check the WhatsApp templates.',
    'Exportar': 'Export',
    'Exportar comprobantes': 'Export invoices',
    'Seleccioná los comprobantes para exportar.': 'Select invoices to export.',
    'Exportar como archivo': 'Export to file',
    'Copiar al portapapeles': 'Copy to clipboard',
    'Copiado al portapapeles.': 'Copied to clipboard.',
    'No se pudo copiar al portapapeles.': 'Could not copy to the clipboard.',
    'Pegá las partes en orden, sin agregar separadores.':
        'Paste the parts in order without adding separators.',
    'Exportación guardada.': 'Export saved.',
    'No se pudo exportar los comprobantes.': 'Could not export invoices.',
    'Predeterminada': 'Default',
    'Usar como predeterminada': 'Set as default',
    'Incluir campo': 'Include field',
    'Seleccioná al menos un campo.': 'Select at least one field.',
    'Incluir cabeceras': 'Include headers',
    'Vista previa': 'Preview',
    'Copiar': 'Copy',
    'Vista previa de exportación': 'Export preview',
    'Todavía no hay comprobantes para la vista previa.':
        'There are no invoices to preview yet.',
    'No se pudo cargar el comprobante para la vista previa.':
        'Could not load the invoice for the preview.',
    'Usá nombres XML válidos y distintos para las etiquetas.':
        'Use valid, unique XML tag names.',
    'Usá nombres distintos para cada campo.':
        'Use unique names for each field.',
    'Género (opcional)': 'Gender (optional)',
    'Género': 'Gender',
    'Contacto': 'Contact',
    'Código de país': 'Country code',
    'Código de área': 'Area code',
    'Buscar por nombre o código': 'Search by name or code',
    'Teléfono (opcional)': 'Phone (optional)',
    'Ingresá un teléfono válido.': 'Enter a valid phone number.',
    '9 · Celular': '9 · Mobile',
    'Sin prefijo móvil': 'No mobile prefix',
    'fijo': 'landline',
    'Masculino': 'Masculine',
    'Femenino': 'Feminine',
    'Sin especificar': 'Unspecified',
    'Titulación (opcional)': 'Title (optional)',
    'Titulación': 'Title',
    'Zona horaria': 'Time zone',
    'Ayuda de plantillas': 'Template help',
    'Podés usar variables y funciones en el asunto y el mensaje.':
        'You can use variables and functions in the subject and message.',
    'Podés usar variables y funciones en el mensaje.':
        'You can use variables and functions in the message.',
    'Nombre y apellido del cliente. También se aceptan {{first_name}} y {{last_name}}.': 'The client’s first and last names. {{first_name}} and {{last_name}} are also supported.',
    'Titulación del cliente, por ejemplo Dra. Si está vacía, se inserta texto vacío.': 'The client’s title, such as Dr. If blank, this inserts an empty string.',
    'Buenos días de 06:00 a 11:59, buenas tardes de 12:00 a 19:59 y buenas noches el resto del día. Usa la hora local del dispositivo.': 'Inserts a Spanish greeting. Morning runs from 06:00 to 11:59, afternoon from 12:00 to 19:59, and night covers the remaining hours. It uses the device’s local time.',
    'Convierte el texto a mayúsculas.': 'Converts the text to uppercase.',
    'Convierte el texto a minúsculas.': 'Converts the text to lowercase.',
    'Pone en mayúscula la inicial de cada palabra y en minúscula el resto.':
        'Capitalizes the first letter of each word and lowercases the rest.',
    'Adapta tratamientos y palabras frecuentes al género indicado. Si falta el género y escribiste una sola variante, conserva el texto.': 'Adapts common Spanish words and titles to the selected gender. When gender is unspecified, a single variant stays as entered.',
    'Podés anidar funciones y variables. Se evalúan de adentro hacia afuera.': 'You can nest functions and variables. They are evaluated from the inside out.',
    'Nombres (opcional)': 'First names (optional)',
    'Apellidos (opcional)': 'Last names (optional)',
    'Nombres': 'First names',
    'Apellidos': 'Last names',
    'Vista previa para': 'Preview for',
    'Vista previa de plantilla': 'Template preview',
    r'Revisá los paréntesis. Usá la sintaxis $(funcion(texto)).':
        r'Check the parentheses. Use the syntax $(function(text)).',
    'Corregí los paréntesis de la plantilla antes de enviarla.':
        'Fix the template parentheses before sending.',
    'Quita los espacios al principio y al final. Podés agrupar una titulación opcional con el apellido.': 'Removes leading and trailing spaces. You can group an optional title with the last name.',
    'Género del ejemplo': 'Example gender',
    'Usá una barra vertical para separar las variantes masculina y femenina. Si falta el género, se usa la primera.': 'Use a vertical bar to separate the masculine and feminine variants. When gender is unspecified, the first variant is used.',
    'Tipo de persona': 'Person type',
    'Persona física': 'Individual',
    'Persona jurídica': 'Legal entity',
    'Sin consultar': 'Not looked up',
    'Razón social': 'Legal name',
    'Inserta la razón social completa de una persona jurídica. Para el resto queda vacía.': 'Inserts the full legal name for a legal entity. Otherwise it inserts an empty string.',
    r'Separá la condición y las dos alternativas con barras verticales. Usá $FISICA, $JURIDICA o $DESCONOCIDA. Si la condición se cumple, se usa la primera alternativa.': r'Separate the condition and both alternatives with vertical bars. Use $FISICA, $JURIDICA, or $DESCONOCIDA. A matching condition uses the first alternative.',
    'Revisá la sintaxis de las funciones y sus paréntesis.':
        'Check function syntax and parentheses.',
    'Corregí la sintaxis de la plantilla antes de enviarla.':
        'Fix the template syntax before sending.',
    'Variables · Insertan datos del cliente. Se escriben entre {{ }}.':
        'Variables · Insert customer data and are written inside {{ }}.',
    r'Constantes · Son condiciones de verdadero o falso. Empiezan con $.':
        r'Constants · True or false conditions. They start with $.',
    r'Funciones · Transforman o eligen texto. Se escriben como $(funcion(texto)) y se pueden anidar.': r'Functions · Transform or select text. Write them as $(function(text)). They can be nested.',
    'Ejemplo': 'Example',
    'Resultado para Ana María García López':
        'Result for Ana María García López',
    'Variables': 'Variables',
    'Constantes': 'Constants',
    'Funciones': 'Functions',
    'Nombres del cliente.': 'Customer’s first names.',
    'Apellidos del cliente.': 'Customer’s last names.',
    'Razón social completa de una persona jurídica.':
        'Full legal name for a legal entity.',
    'Título del cliente, como Dra. Puede quedar vacío.':
        'Customer title, such as Dr. It can be blank.',
    'Saludo según la hora local del dispositivo.':
        'Greeting based on the device’s local time.',
    'El padrón identifica al cliente como persona física.':
        'The registry identifies the customer as an individual.',
    'El padrón identifica al cliente como persona jurídica.':
        'The registry identifies the customer as a legal entity.',
    'La ficha todavía no tiene un tipo informado por el padrón.':
        'The registry has not provided a person type yet.',
    'Quita los espacios al principio y al final.':
        'Removes leading and trailing spaces.',
    'Adapta tratamientos frecuentes al género. Podés escribir dos variantes separadas por |. Si el género está vacío, se usa la primera variante o se conserva el texto cuando hay una sola.': 'Adapts common forms of address to the customer’s gender. Separate two variants with |. If gender is blank, it uses the first variant or keeps the text when there is only one.',
    'Elige la primera alternativa si la condición es verdadera. Si es falsa, elige la segunda.': 'Chooses the first alternative when the condition is true and the second when false.',
    r'Constantes · Insertan texto o representan una condición. Empiezan con $.':
        r'Constants · Insert text or represent a condition. They start with $.',
    'Actualizaciones': 'Updates',
    'Actualización obligatoria': 'Required update',
    'Actualización disponible': 'Update available',
    'Versión instalada': 'Installed version',
    'Instalá esta versión o una posterior para volver a usar ARCAde.':
        'Install this version or later to use ARCAde again.',
    'Buscando actualizaciones…': 'Checking for updates…',
    'No se pudieron consultar las actualizaciones.':
        'Could not check for updates.',
    'Tenés la última versión.': 'You have the latest version.',
    'Actualizar': 'Update',
    'Ahora no': 'Not now',
    'Esta versión no incluye notas de cambios.': 'This version has no release notes.',
    'No hay un instalador disponible para este dispositivo.': 'There is no installer for this device.',
    'Descargando actualización…': 'Downloading update…',
    'Instalando actualización…': 'Installing update…',
    'No se pudo descargar la actualización.': 'Could not download the update.',
    'No se pudo abrir el instalador.': 'Could not open the installer.',
    'No se pudo iniciar la actualización de macOS.':
        'Could not start the macOS update.',
    'Buscar actualizaciones': 'Check for updates',
    'No volver a mostrar esta versión': 'Hide notice for this version',
    'Seguridad': 'Security',
    'Integridad de datos': 'Data integrity',
    'Funciones nuevas': 'New features',
    'Correcciones': 'Fixes',
    'Mantenimiento': 'Maintenance',
    'Si el navegador no se abre, copiá el enlace y pegalo en otro navegador.': 'If your browser does not open, copy the link and paste it into another browser.',
    'Copiar enlace de Google': 'Copy Google link',
    'Enlace copiado': 'Link copied',

    'No se pudo actualizar la configuración compartida.':
        'Could not refresh shared settings.',
    'No se pudieron revisar los certificados en Drive.':
        'Could not check certificates in Drive.',
    'No se pudo guardar el idioma en este dispositivo.':
        'Could not save the language on this device.',
    'No se pudo guardar la preferencia en este dispositivo.':
        'Could not save the preference on this device.',

    'Campo': 'Field',
    'Registro disponible': 'Record available',
    'Conservar': 'Keep',
    'Tipo de plantilla': 'Template type',
    'Configuración de la plantilla': 'Template settings',
    'Versión de la plantilla': 'Template version',
    'Revisar cambios': 'Review changes',
    'Cambios por revisar': 'Changes to review',
    'En este dispositivo': 'On this device',
    'En Drive': 'In Drive',
    'Elegí qué valor querés guardar en cada campo.':
        'Choose which value to keep for each field.',
    'Elegí qué versión querés conservar.': 'Choose which version to keep.',
    'Registro eliminado': 'Record deleted',
    'Guardar versión elegida': 'Save selected version',
    'Contenido de la plantilla': 'Template content',
    'No se pudo guardar la versión elegida.':
        'Could not save the selected version.',
    'El registro cambió. Volvé a revisar las versiones.':
        'The record changed. Review the versions again.',

    'Usar este perfil al abrir': 'Use this profile on startup',
    'Perfil predeterminado': 'Default profile',
    'Perfil predeterminado guardado.': 'Default profile saved.',
    'No se pudo leer el perfil predeterminado.':
        'Could not read the default profile.',
    'No se pudo guardar el perfil predeterminado.':
        'Could not save the default profile.',
    'Conectate a Google Drive para cambiar la contraseña de un perfil.':
        'Connect to Google Drive to change a profile password.',
    'Cómo dar de baja un certificado': 'How to revoke a certificate',
    'Contacto oficial de ARCA': 'Official ARCA contact',
    'Para solicitar instrucciones de baja de un certificado de Web Services, consultá a ARCA por su canal de producción: sri@arca.gob.ar.': 'For instructions on revoking a Web Services certificate, contact ARCA production support at sri@arca.gob.ar.',
    'Administración de Certificados Digitales':
        'Digital Certificate Administration',
    'Padrón A5 (Constancia de Inscripción)': 'A5 Registry (Tax Registration)',
    'Padrón A13': 'A13 Registry',
    'Facturación Electrónica (WSFE)': 'Electronic Invoicing (WSFE)',
    'Administración de Puntos de Venta y Domicilios':
        'Points of Sale and Addresses',
    'Nueva plantilla': 'New template',
    'Editar plantilla': 'Edit template',
    'Eliminar plantilla': 'Delete template',
    'Alias': 'Alias',
    'Asunto': 'Subject',
    'Texto de la plantilla': 'Template text',
    'Completá este campo.': 'Fill in this field.',
    'Usá estas variables en el asunto o el texto para insertar el nombre del cliente.': 'Use these variables in the subject or body to insert the customer’s name.',
    'Usá estas variables en el texto para insertar el nombre del cliente.':
        'Use these variables in the text to insert the customer’s name.',
    'Ya existe una plantilla con ese alias.':
        'A template already uses that alias.',
    'No se pudieron cargar las plantillas.': 'Could not load the templates.',
    'No se pudo guardar la plantilla.': 'Could not save the template.',
    'No se pudo preparar el envío por Gmail.':
        'Could not prepare the Gmail message.',

    'Enviar comprobantes': 'Send invoices',
    'Enviar comprobantes por WhatsApp': 'Send invoices via WhatsApp',
    'Enviar por WhatsApp': 'Send via WhatsApp',
    'Plantilla de WhatsApp': 'WhatsApp template',
    'Cliente sin número internacional válido':
        'Customer has no valid international number',
    'Mensajes enviados por WhatsApp': 'WhatsApp messages sent',
    'Envíos sin confirmar': 'Unconfirmed sends',
    'No se pudo preparar el envío por WhatsApp.':
        'Could not prepare WhatsApp delivery.',
    'Configurar WhatsApp': 'Set up WhatsApp',
    'Desvincular WhatsApp': 'Unlink WhatsApp',
    'WhatsApp vinculado': 'WhatsApp linked',
    'Vincular WhatsApp de demostración': 'Link demo WhatsApp',
    'En WhatsApp, abrí Dispositivos vinculados y elegí Vincular un dispositivo.':
        'In WhatsApp, open Linked devices and select Link a device.',
    'Este QR es de ejemplo. Simulá el escaneo para completar la vinculación.':
        'This is a sample QR code. Simulate scanning it to finish linking.',
    'Simular escaneo': 'Simulate scan',
    'Cancelar vinculación': 'Cancel linking',
    'Código': 'Code',
    'Esperando la confirmación de WhatsApp…':
        'Waiting for WhatsApp confirmation…',
    'Tu número de WhatsApp': 'Your WhatsApp number',
    'Se borró la autorización del dispositivo y de Drive. Si el dispositivo sigue apareciendo en WhatsApp, quitalo desde Dispositivos vinculados.': 'The authorization was removed from this device and Drive. If the device still appears in WhatsApp, remove it from Linked devices.',
    'WhatsApp desvinculado.': 'WhatsApp unlinked.',
    'No se pudo desvincular WhatsApp.': 'Could not unlink WhatsApp.',
    'No se pudo leer la vinculación guardada de WhatsApp.':
        'Could not read the saved WhatsApp authorization.',
    'Forzar desvinculación de WhatsApp': 'Force unlink WhatsApp',
    'Borrar autorización': 'Clear authorization',
    'Se borrará la autorización del dispositivo y de Drive. Si el dispositivo sigue apareciendo en WhatsApp, quitalo desde Dispositivos vinculados.': 'The authorization will be removed from this device and Drive. If the device still appears in WhatsApp, remove it from Linked devices.',
    'Instrucciones': 'Instructions',
    'Paso anterior': 'Previous step',
    'Paso siguiente': 'Next step',
    'En WhatsApp, abrí el menú y tocá Dispositivos vinculados.':
        'In WhatsApp, open the menu and tap Linked devices.',
    'En WhatsApp, abrí el menú y tocá Dispositivos vinculados. Tocá Vincular un dispositivo y escaneá el QR.': 'In WhatsApp, open the menu and tap Linked devices. Tap Link a device and scan the QR code.',
    'En WhatsApp, tocá tu perfil abajo a la derecha y elegí Dispositivos vinculados.':
        'In WhatsApp, tap your profile in the lower-right corner, then tap Linked devices.',
    'En WhatsApp, tocá tu perfil abajo a la derecha y elegí Dispositivos vinculados. Tocá Vincular un dispositivo y escaneá el QR.':
        'In WhatsApp, tap your profile in the lower-right corner, then tap Linked devices. Tap Link a device and scan the QR code.',
    'Tocá Vincular un dispositivo y elegí Vincular con el número de teléfono.':
        'Tap Link a device and choose Link with phone number.',
    'Ingresá el código que muestra ARCAde.':
        'Enter the code displayed by ARCAde.',
    'Configurar Gmail': 'Set up Gmail',
    'Correo Gmail remitente': 'Gmail sender address',
    'Ingresá un correo Gmail válido.': 'Enter a valid Gmail address.',
    'Autorizar Gmail': 'Authorize Gmail',
    'Desvincular Gmail': 'Disconnect Gmail',
    'Gmail vinculado': 'Gmail connected',
    'Enviar comprobantes por email': 'Email invoices',
    'Enviar por Gmail': 'Send with Gmail',
    'Plantilla de email': 'Email template',
    'Plantilla': 'Template',
    'Cliente sin correo válido': 'Customer has no valid email',
    'Seleccioná los comprobantes para enviar.': 'Select the invoices to send.',
    'Seleccionar todos los de esta página': 'Select all on this page',
    'Cliente sin teléfono válido': 'Customer has no valid phone number',
    '¿Seleccionar todos los comprobantes que coinciden con el filtro?':
        'Select all invoices matching the filter?',
    'No se pudieron seleccionar todos los comprobantes.':
        'Could not select all invoices.',
    'Comprobantes seleccionados': 'Selected invoices',
    'Cancelar selección': 'Cancel selection',
    'Enviando comprobantes…': 'Sending invoices…',
    'Correos enviados': 'Emails sent',
    'Gmail no confirmó todos los envíos.':
        'Gmail did not confirm every delivery.',
    'No se pudo actualizar la conexión de Gmail.':
        'Could not update the Gmail connection.',
    'Todavía no hay plantillas de este tipo.': 'No templates of this type yet.',
    'WhatsApps': 'WhatsApp',
    'Facturas': 'Invoices',
    'Omitir': 'Skip',

    'Mostrar SKU como código en comprobantes':
        'Show SKU as item code on invoices',
    'Desde': 'From',
    'Hasta': 'To',
    'Elegir fecha': 'Choose date',
    'Períodos facturados': 'Billing periods',
    'Períodos de vencimiento': 'Payment due periods',
    'Fin de semana actual': 'End of this week',
    'Fin de la próxima semana': 'End of next week',
    'Personalizado': 'Custom',
    'Hoy': 'Today',
    'Fin de mes actual': 'End of this month',
    'Fin del próximo mes': 'End of next month',
    'Otros períodos': 'Other periods',
    'Semana anterior': 'Previous week',
    'Semana actual': 'Current week',
    'Semana siguiente': 'Next week',
    'Día anterior': 'Previous day',
    'Día actual': 'Current day',
    'Día siguiente': 'Next day',
    'Revisá desde, hasta y vencimiento en las filas que incluyen servicios.': 'Check the start date, end date and payment due date for rows that include services.',
    'Mes anterior': 'Previous month',
    'Mes actual': 'Current month',
    'Mes siguiente': 'Next month',
    'Confirmar lote en producción': 'Confirm production batch',
    'Confirmar lote de demostración': 'Confirm demo batch',
    'Lote de demostración emitido.': 'Demo batch issued.',
    'Lote emitido.': 'Batch issued.',
    'Guardado pendiente': 'Save pending',
    'No se pudo determinar el IVA del receptor.':
        'Could not determine the recipient VAT status.',
    'Facturación masiva': 'Bulk invoicing',
    'Utilizar estadísticas para optimizar el uso':
        'Use statistics to optimize billing',
    'Sugiere clientes y productos usando el historial de facturación de este perfil.': 'Suggest customers and products based on this profile’s invoice history.',
    'Seleccionar clientes': 'Select customers',
    'Buscar por nombre, CUIT/CUIL o grupo':
        'Search by name, CUIT/CUIL or group',
    'Agregar productos': 'Add products',
    'Total': 'Total',
    'Autorizado': 'Authorized',
    '¿Preparar otro lote?': 'Prepare another batch?',
    'Los comprobantes ya autorizados siguen en Comprobantes.':
        'Authorized documents are still available under Invoices.',
    'Un toque edita. Dos copian a las filas siguientes del grupo. Tres copian a todas las filas siguientes.': 'Tap once to edit. Tap twice to copy to later rows in the group. Tap three times to copy to all later rows.',
    'Revisar IVA del lote': 'Review batch VAT',

    'En comprobantes C, el precio ingresado es final y el IVA no se discrimina.': 'For type C invoices and credit notes, the price entered is final and VAT is not itemized.',
    'Preferencia del catálogo. En comprobantes C se usa el precio final ingresado.': 'Catalog preference. Type C invoices and credit notes use the final price entered.',

    "Ingresá los importes a acreditar sin IVA.":
        "Enter credit amounts excluding VAT.",
    "Ingresá los importes a acreditar con IVA incluido.":
        "Enter credit amounts including VAT.",
    "Tipo de factura asociada": "Associated invoice type",
    "Emitir Nota de crédito A": "Issue credit note A",
    "Emitir Nota de crédito B": "Issue credit note B",
    "Emitir Nota de crédito A en producción":
        "Issue credit note A in production",
    "Emitir Nota de crédito B en producción":
        "Issue credit note B in production",
    "Emitir Factura C en producción": "Issue invoice C in production",
    "Emitir Nota de crédito C en producción":
        "Issue credit note C in production",
    "Fecha de emisión": "Issue date",
    "Inicio del período": "Period start",
    "Fin del período": "Period end",
    "Vencimiento de pago": "Payment due",
    "Nivel principal": "Top level",
    "Grupo principal": "Parent group",
    "Ingresá tu clave fiscal para consultar los datos del emisor en ARCA.":
        "Enter your tax password to look up the issuer in ARCA.",
    "Cuenta vinculada. Si la pestaña de Google sigue abierta, ya podés cerrarla.":
        "Account connected. You can close the Google tab if it is still open.",
    "No se pudieron cargar clientes y productos.":
        "Could not load customers and products.",
    "No se pudo cargar la factura original.":
        "Could not load the original invoice.",
    "Respaldo importado en Google Drive.": "Backup imported into Google Drive.",
    "Respaldo ZIP guardado.": "ZIP backup saved.",
    "Datos locales eliminados.": "Local data cleared.",
    "Ingresá una descripción.": "Enter a description.",
    "Ingresá un precio válido.": "Enter a valid price.",
    "Registro de diagnóstico activado.": "Diagnostic logging enabled.",
    "Registro de diagnóstico desactivado.": "Diagnostic logging disabled.",
    "Registro de diagnóstico copiado.": "Diagnostic log copied.",
    "IVA Responsable Inscripto": "VAT-registered taxpayer",
    "Responsable Monotributo": "Monotributo taxpayer",
    "Consumidor Final": "Final consumer",
    'Consumidor final sin identificar': 'Unidentified final consumer',
    'Agregar consumidor final sin identificar':
        'Add unidentified final consumer',
    'Quitar fila': 'Remove row',
    r'Para un total de $10.000.000 o más, identificá al consumidor final antes de emitir.': 'Identify the final consumer before issuing an invoice totaling ARS 10,000,000 or more.',
    "IVA Sujeto Exento": "VAT-exempt taxpayer",
    "Sujeto No Categorizado": "Uncategorized taxpayer",
    "Proveedor del Exterior": "Foreign supplier",
    "Cliente del Exterior": "Foreign customer",
    "IVA No Alcanzado": "Outside the scope of VAT",
    "Monotributista Social": "Social Monotributo taxpayer",
    "Entrá al Administrador de Relaciones de Clave Fiscal y elegí el CUIT con el que vas a operar. Abrí Nueva relación y seleccioná Consulta a Padrón Alcance 13 (ws_sr_padron_a13).\n\nEn Representante, buscá y elegí arcade en la lista Computador Fiscal. Confirmá la selección y luego la nueva relación. Repetí el trámite para Facturación Electrónica (wsfe) y para Constancia de Inscripción (ws_sr_constancia_inscripcion), que permite consultar la condición de IVA del receptor.": "Open the Tax Password Relations Manager and select the CUIT you will use. Open New relationship and select A13 Registry Lookup (ws_sr_padron_a13).\n\nUnder Representative, select arcade from the Tax Computer list. Confirm the selection and the new relationship. Repeat this process for Electronic Invoicing (wsfe) and Registration Details (ws_sr_constancia_inscripcion), which provides the recipient’s VAT status.",
    "Datos ocultos. En Google Drive desde una computadora, verificá tu cuenta y abrí Configuración, Administrar aplicaciones, ARCAde y Opciones. Si aparece “Eliminar datos ocultos de la aplicación”, revisá el aviso de Google. Este paso elimina la configuración y los respaldos ocultos de forma definitiva.\n\nCopias locales. Revisá por separado los CSV, PDF y respaldos exportados de cada dispositivo. Conservar una copia recuperable permite regenerar los comprobantes. Borrar archivos no anula comprobantes autorizados por ARCA.": "Hidden data. On a computer, open Google Drive, verify your account, and go to Settings, Manage apps, ARCAde and Options. If Delete hidden app data appears, read Google’s notice. This permanently deletes hidden settings and backups.\n\nLocal copies. Check the CSV files, PDFs and exported backups on each device. Keeping a recoverable copy lets you regenerate invoices. Deleting files does not void invoices authorized by ARCA.",

    'Simulada': 'Simulated',
    'No se pudo verificar el certificado.': 'Could not verify the certificate.',
    'Ingresá los 11 dígitos del CUIT/CUIL.':
        'Enter the 11 digits of the CUIT/CUIL.',
    'Ingresá tu CUIT de 11 dígitos y la clave fiscal.':
        'Enter your 11-digit CUIT and tax password.',
    'Ingresá el nombre.': 'Enter a name.',
    'Ingresá un email válido.': 'Enter a valid email address.',
    'Ingresá un importe con hasta 2 decimales.':
        'Enter an amount with up to 2 decimal places.',
    'El importe supera el total facturado de este ítem.':
        'The amount exceeds the invoiced total for this item.',
    'La cantidad supera la facturada en este ítem.':
        'The quantity exceeds the invoiced quantity for this item.',
    'Usá un valor mayor a 0 con hasta 3 decimales.':
        'Use a value above 0 with up to 3 decimal places.',
    'Elegí un cliente.': 'Choose a customer.',
    'Ingresá un número válido.': 'Enter a valid number.',
    'Ingresá un concepto.': 'Enter an item description.',
    'El padrón no encontró ese DNI.': 'The registry could not find that DNI.',
    'El padrón no encontró ese CUIT/CUIL.':
        'The registry could not find that CUIT/CUIL.',
    'No se pudo consultar el padrón. Volvé a intentar.':
        'The registry lookup failed. Try again.',
    'Ingresá un DNI de 7 u 8 dígitos o un CUIT/CUIL de 11 dígitos.':
        'Enter a 7- or 8-digit DNI or an 11-digit CUIT/CUIL.',
    'Punto de venta': 'Point of sale',
    'Número de factura': 'Invoice number',

    'Cambiar contraseña': 'Change password',
    'Editar borrador': 'Edit draft',
    'Agregar borrador': 'Add draft',
    'Editar cliente': 'Edit customer',
    'Datos del nuevo cliente': 'New customer details',
    'Sin grupo': 'No group',
    'Grupo': 'Group',
    'Contraseña incorrecta.': 'Incorrect password.',
    'Consultar datos del emisor': 'Look up issuer details',
    'Conectando con ARCA…': 'Connecting to ARCA…',
    'Completando la configuración…': 'Finishing setup…',
    'No se pudieron descargar los comprobantes.':
        'Could not download invoices.',
    'No se pudo sincronizar el catálogo de productos.':
        'Could not sync the product catalog.',
    'Todavía no hay borradores': 'No drafts yet',
    'No se pudieron cargar los borradores': 'Could not load drafts',
    'Los borradores quedan guardados en este dispositivo.':
        'Drafts are stored on this device.',
    'Los borradores de demostración se conservan durante esta sesión.':
        'Demo drafts are available for this session.',
    "Clientes": "Customers",
    "Comprobantes": "Invoices",
    "Borradores": "Drafts",
    "Plantillas": "Templates",
    "Productos": "Products",
    'Envíos simulados': 'Simulated sends',
    'Los perfiles y respaldos simulados están en la carpeta demo del almacenamiento de ARCAde. Para borrar toda la demo, cerrá ARCAde y eliminá esa carpeta.': 'Simulated profiles and backups are in the demo folder of ARCAde storage. To erase the demo, close ARCAde and delete this folder.',
    'Modo demo': 'Demo mode',
    'Activar modo demo': 'Enable demo mode',
    'Desactivar modo demo': 'Disable demo mode',
    'Mantiene los cambios de este perfil al día en Google Drive.':
        'Keeps this profile’s changes up to date in Google Drive.',
    'Sincronizar Drive cada': 'Sync Drive every',
    'Usá perfiles, certificados y servicios simulados.':
        'Use simulated profiles, certificates and services.',
    'Google Drive simulado': 'Simulated Google Drive',
    'No se pudo cambiar el modo de ARCAde.':
        'Could not change the ARCAde mode.',
    'Ingresá un CUIT/CUIL con prefijo y dígito verificador válidos.':
        'Enter a CUIT/CUIL with a valid prefix and check digit.',
    'El respaldo pertenece a otro modo de ARCAde.':
        'This backup belongs to another ARCAde mode.',
    'Esta operación usa un certificado de demostración.':
        'This operation uses a demo certificate.',
    'El certificado de demostración se puede quitar desde Configuración.':
        'You can remove the demo certificate from Settings.',
    "Configuración": "Settings",
    "Idioma": "Language",
    "Emitir factura": "Issue invoice",
    "Alícuota de IVA": "VAT rate",
    "Emitir Factura A en producción": "Issue Invoice A in production",
    "Guardar copia de la autorización en Google Drive": "Save a copy of the authorization in Google Drive",
    "Permite usar esta autorización en tus otros dispositivos sin volver a vincular.": "Use this authorization on your other devices without linking again.",
    "Eliminar copia de Drive": "Delete Drive copy",
    "Eliminar copia de autorización de Google Drive": "Delete authorization copy from Google Drive",
    "La autorización de este dispositivo se conserva. Tus otros dispositivos ya no podrán recuperarla desde Drive.": "This device keeps its authorization. Your other devices will no longer be able to restore it from Drive.",
    "Eliminar copia": "Delete copy",
    "Se eliminó la copia de autorización de Google Drive.": "The authorization copy was deleted from Google Drive.",
    "No se pudo eliminar la copia de autorización de Google Drive.": "Could not delete the authorization copy from Google Drive.",
    "Factura A": "Invoice A",
    "Factura B": "Invoice B",
    "Nota de crédito A": "Credit note A",
    "Nota de crédito B": "Credit note B",
    "Previsualizar": "Preview",
    "Precio unitario": "Unit price",
    "Emitir Factura B en producción": "Issue Invoice B in production",
    "Confirmar factura en producción": "Review production invoice",
    "Precio c/IVA": "Prices include VAT",
    "Precio unitario (ARS)": "Unit price (ARS)",
    "Precio unitario con IVA (ARS)": "Unit price including VAT (ARS)",
    "Cambiar perfil de ARCA": "Switch ARCA profile",
    "Perfiles": "Profiles",
    "Nuevo perfil": "New profile",
    "Eliminar perfil": "Remove profile",
    "Abrir perfil": "Open profile",
    "Crear perfil": "Create profile",
    "Contraseña del perfil": "Profile password",
    "Asignar una contraseña": "Set a password",
    "Ingresá una contraseña.": "Enter a password.",
    "Contraseña actual": "Current password",
    "Nueva contraseña": "New password",
    "Guardar contraseña": "Save password",
    "Dejala vacía para quitar la contraseña.":
        "Leave blank to remove the password.",
    "Dejala vacía si el perfil no usa contraseña.":
        "Leave blank if the profile has no password.",
    "Si ya existía, ingresá su contraseña anterior.":
        "If the profile already exists, enter its previous password.",
    "El perfil dejará de aparecer en el selector. Sus archivos quedarán archivados.": "The profile will be removed from the selector. Its files will be archived.",
    "Este CUIT/CUIL quedará asociado a los comprobantes, clientes y archivos de la instalación anterior.": "This CUIT/CUIL will be associated with the invoices, customers and files from the previous installation.",
    "Cambiando de perfil": "Switching profile",
    "Cargando perfil": "Loading profile",
    "Procesando perfil": "Processing profile",
    "Cancelar": "Cancel",
    "Confirmar": "Confirm",
    "Eliminar": "Delete",
    "Editar": "Edit",
    "Guardar": "Save",
    "Cerrar": "Close",
    "Continuar": "Continue",
    "Volver": "Back",
    "Guardar cambios": "Save changes",
    "Más opciones": "More options",
    "Ocultar opciones": "Hide options",
    "Eliminar borrador": "Delete draft",
    "Se eliminará el borrador y sus ítems.":
        "This draft and its items will be deleted.",
    "Eliminar cliente": "Delete customer",
    "Eliminar producto": "Delete product",
    "Nuevo grupo": "New group",
    "Nuevo grupo de productos": "New product group",
    "Nombre del grupo": "Group name",
    "Grupo superior": "Parent group",
    "Crear grupo": "Create group",
    "Descargar PDF": "Download PDF",
    "Abrir PDF": "Open PDF",
    "Logo del comprobante": "Invoice logo",
    "Elegí una imagen SVG, PNG o JPEG.": "Choose an SVG, PNG or JPEG image.",
    "Quitar logo": "Remove logo",
    "Elegir imagen": "Choose image",
    "Datos del emisor": "Issuer details",
    "Confirmá los datos que aparecerán en el PDF. Si ARCA informa solo un mes, se sugiere el día 1.": "Confirm the details that will appear in the PDF. If ARCA provides only a month, the first day is suggested.",
    "Fecha de inicio de actividades": "Business start date",
    "DD/MM/AAAA": "DD/MM/YYYY",
    "Ingresos Brutos": "Gross income tax",
    "Régimen, condición o número de inscripción":
        "Tax regime, status or registration number",
    "Más tarde": "Later",
    "Buscar por cliente, CUIT/CUIL o ítem":
        "Search by customer, CUIT/CUIL or item",
    "Nuevo comprobante": "New invoice",
    "Crear punto de venta ARCAde": "Create ARCAde point of sale",
    "Crear en ARCA": "Create in ARCA",
    "No hay borradores que coincidan con la búsqueda.":
        "No drafts match your search.",
    "Simular emisión": "Simulate issuance",
    "Facturar": "Issue invoice",
    "Nuevo cliente": "New customer",
    "Buscar por nombre, CUIT/CUIL, contacto o grupo":
        "Search by name, CUIT/CUIL, contact or group",
    "No hay clientes que coincidan con la búsqueda.":
        "No customers match your search.",
    "Todavía no hay clientes": "No customers yet",
    "No se pudieron cargar los clientes.": "Could not load customers.",
    "No se pudieron cargar los grupos.": "Could not load groups.",
    "Nuevo producto": "New product",
    "Editar producto": "Edit product",
    "Buscar por descripción o SKU": "Search by description or SKU",
    "No hay productos para mostrar.": "No products to show.",
    "Opciones del producto": "Product options",
    "Descripción": "Description",
    "SKU (opcional)": "SKU (optional)",
    "Guardar producto": "Save product",
    "Nuevo borrador": "New draft",
    "Sincronización": "Sync",
    "Sincronizar cada": "Sync every",
    "Cantidad": "Quantity",
    "Unidad": "Unit",
    "Segundos": "Seconds",
    "Minutos": "Minutes",
    "Horas": "Hours",
    "Días": "Days",
    "Sincronizar ahora": "Sync now",
    "Sincronizando…": "Syncing…",
    "Sincronización completada.": "Sync complete.",
    "Cambiar contraseña del perfil": "Change profile password",
    "Copiar registro de diagnóstico": "Copy diagnostic log",
    "Descargar certificado y clave": "Download certificate and key",
    "Eliminar certificado de ARCA": "Delete ARCA certificate",
    "Limpiar datos locales": "Clear local data",
    "Borrar datos locales": "Delete local data",
    "Cuenta de Google sin vincular": "Google account disconnected",
    "En esta demo se trabaja con datos ficticios.":
        "This demo uses sample data.",
    "Procesando la solicitud de Google…": "Processing the Google request…",
    "Esta compilación necesita la configuración OAuth de escritorio de ARCAde.":
        "This build requires the ARCAde desktop OAuth configuration.",
    "Exportar respaldo ZIP": "Export ZIP backup",
    "Importar respaldo ZIP": "Import ZIP backup",
    "Desvincular de este dispositivo": "Disconnect this device",
    "Certificado de ARCA": "ARCA certificate",
    "Verificando el certificado…": "Checking the certificate…",
    "Configurar ARCA": "Set up ARCA",
    "Conectate a internet para recuperar o configurar el certificado.":
        "Connect to the internet to recover or set up the certificate.",
    "Descargar PDF de ejemplo": "Download sample PDF",
    "Cómo eliminar mis datos": "How to delete my data",
    "Peligro: eliminación manual de datos": "Warning: manual data deletion",
    "Actualizar facturas": "Refresh invoices",
    "Sin conexión a Google. Consultando la última copia local.":
        "Offline from Google. Showing the latest local copy.",
    "Buscar por número, cliente o CUIT/CUIL":
        "Search by number, customer or CUIT/CUIL",
    "Ordenar por": "Sort by",
    "Ordenar comprobantes": "Sort invoices",
    "Número": "Number",
    "Fecha": "Date",
    "Monto": "Amount",
    "Nombre": "Name",
    "Dirección": "Direction",
    "Descendente": "Descending",
    "Ascendente": "Ascending",
    "No se pudo leer la copia local de comprobantes.":
        "Could not read the local copy of your invoices.",
    "No hay comprobantes que coincidan con la búsqueda.":
        "No invoices match your search.",
    "Ver o descargar PDF": "View or download PDF",
    "Generar nota de crédito": "Create credit note",
    "Anterior": "Previous",
    "Siguiente": "Next",
    "¿Guardar como borrador?": "Save as draft?",
    "Podés retomar el comprobante desde Borradores.":
        "You can resume this invoice from Drafts.",
    "Seguir editando": "Keep editing",
    "Descartar cambios": "Discard changes",
    "Guardar borrador": "Save draft",
    "No se pudo guardar el cliente.": "Could not save the customer.",
    "Datos del comprobante": "Invoice details",
    "Usá datos ficticios en esta demostración.":
        "Use sample data in this demo.",
    "Tipo de comprobante": "Document type",
    "Factura": "Invoice",
    "Factura C": "Invoice C",
    "Nota de crédito": "Credit note",
    "Nota de crédito C": "Credit note C",
    "Emitir Factura C": "Issue invoice C",
    "Emitir Nota de crédito C": "Issue credit note C",
    "Procesando…": "Processing…",
    "Quitá los ítems que no querés acreditar y ajustá las cantidades o los importes de los demás.": "Remove the items you do not want to credit and adjust the quantities or amounts of the remaining items.",
    "Cliente": "Customer",
    'Buscar cliente por Nombre / Razón social (Beta)':
        'Find customer by name / business name (Beta)',
    'Proveedor de terceros': 'Third-party provider',
    'Esta funcionalidad utiliza un proveedor de terceros para la búsqueda.':
        'This feature uses a third-party provider for searches.',
    'Nombre / Razón social': 'Name / Business name',
    'Ingresá un nombre o razón social.': 'Enter a name or business name.',
    'No se encontraron coincidencias.': 'No matches found.',
    'No se pudo consultar el proveedor.': 'Could not reach the provider.',
    'No se pudo consultar el padrón.': 'Could not query the tax registry.',
    'El padrón no informó un domicilio fiscal.':
        'The tax registry did not provide a fiscal address.',
    'Domicilio fiscal': 'Fiscal address',
    'Ver más detalles': 'View more details',
    'Cargar más resultados': 'Load more results',
    'años': 'years old',
    "Buscar cliente por DNI o CUIT/CUIL": "Find customer by DNI or CUIT/CUIL",
    "Agregar ítem": "Add item",
    "Quitar ítem": "Remove item",
    "Producto del catálogo": "Catalog product",
    "Concepto": "Item description",
    "IVA del receptor": "Recipient VAT status",
    "Seleccioná una condición": "Select a status",
    "Domicilio del receptor": "Recipient address",
    "Condición de venta": "Payment terms",
    "Contado": "Cash",
    "Cuenta Corriente": "On account",
    "Servicios": "Services",
    "Productos y servicios": "Products and services",
    "Período facturado": "Billing period",
    "Referencia": "Reference",
    "Último": "Previous",
    "Actual": "Current",
    "Próximo": "Next",
    "Mes": "Month",
    "Semana": "Week",
    "Día": "Day",
    "El fin del período debe ser igual o posterior al inicio.":
        "The billing period must end on or after its start date.",
    "El vencimiento debe ser igual o posterior a la emisión.":
        "The payment due date must be on or after the issue date.",
    "Clave fiscal": "Tax password",
    "Nombre o razón social": "Name or registered business name",
    "Domicilio": "Address",
    "Email (opcional)": "Email (optional)",
    "Celular (opcional)": "Mobile phone (optional)",
    "Guardar cliente": "Save customer",
    "Padrón simulado. Probá con 10000001 o 10000002.":
        "Demo registry. Try 10000001 or 10000002.",
    "DNI o CUIT/CUIL": "DNI or CUIT/CUIL",
    "Buscar cliente": "Find customer",
    "DNI, CUIT, CUIL o nombre y apellido": "DNI, CUIT, CUIL or full name",
    "Ingresá un DNI, CUIT, CUIL o nombre y apellido.":
        "Enter a DNI, CUIT, CUIL or full name.",
    "Buscar en padrón": "Search registry",
    "Elegí el CUIT/CUIL del cliente.": "Choose the customer’s CUIT/CUIL.",
    "Usar cliente": "Use customer",
    "Demostración": "Demo",
    "Verificando": "Checking",
    "Vinculada": "Connected",
    "Sin vincular": "Disconnected",
    "Sin conexión": "Offline",
    "Acceso bloqueado": "Access blocked",
    "Vincular cuenta de Google": "Connect Google account",
    "Reconectar cuenta": "Reconnect account",
    "No se pudo guardar la configuración en Drive.":
        "Could not save settings to Drive.",
    "ARCAde": "ARCAde",
  },
};

String uiWords(BuildContext context, String value) {
  final words = _translations[Localizations.localeOf(context).languageCode];
  if (words == null) return value;
  final translated = words[value];
  if (translated != null) return translated;
  for (final (source, target) in _englishPrefixes) {
    if (value.startsWith(source))
      return '$target${value.substring(source.length)}';
  }
  return value;
}

const _englishPrefixes = [
  ('Eliminar ', 'Delete '),
  ('Copiar parte ', 'Copy part '),
  ('Opciones de ', 'Options for '),
  ('Página ', 'Page '),
  (
    'Comprobantes autorizados en el lote: ',
    'Invoices authorized in this batch: ',
  ),
  ('Tiempo restante estimado en ARCA: ', 'Estimated time remaining in ARCA: '),
  ('Vinculada · ', 'Connected · '),
  ('Factura asociada · ', 'Associated invoice · '),
  ('Punto de venta ARCAde · ', 'ARCAde point of sale · '),
  ('Inicio del período · ', 'Period start · '),
  ('Fin del período · ', 'Period end · '),
  ('Vencimiento de pago · ', 'Payment due · '),
];

class UiText extends Text {
  const UiText(
    super.data, {
    super.key,
    super.style,
    super.textAlign,
    super.maxLines,
    super.overflow,
    super.softWrap,
  });

  @override
  Widget build(BuildContext context) {
    final value = data!;
    final translated = uiWords(context, value);
    if (translated == value) return super.build(context);
    return Text(
      translated,
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
    ).build(context);
  }
}

class CopyableText extends StatelessWidget {
  const CopyableText({super.key, required this.child});

  final Text child;

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android ||
        child.overflow != null ||
        child.softWrap == false) {
      return SelectionArea(child: child);
    }

    final value = child.data!;
    return SelectableText(
      child is UiText ? uiWords(context, value) : value,
      style: child.style,
      textAlign: child.textAlign,
      maxLines: child.maxLines ?? DefaultTextStyle.of(context).maxLines,
    );
  }
}
