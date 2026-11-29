const workspaceSchemaVersion = 5;

const _templateHeaders = ['id', 'name', 'version', 'configuration'];
const _invoiceHeaders = [
  'id',
  'client_id',
  'client_name',
  'status',
  'currency',
  'subtotal',
  'created_at',
];
const _invoiceItemHeaders = [
  'id',
  'invoice_id',
  'description',
  'quantity',
  'unit_price',
  'subtotal',
];

const workspaceHeadersV5 = <String, List<String>>{
  'templates': [..._templateHeaders, 'logo_hash', 'firma_hash'],
  'clients': [
    'id',
    'nombre_completo',
    'cuit_cuil',
    'direccion',
    'email',
    'celular',
    'grupo',
  ],
  'products': [
    'id',
    'descripcion',
    'precio_iva_incluido_ars',
    'sku',
    'group_id',
  ],
  'invoices': [
    ..._invoiceHeaders,
    'cuit_cuil_cliente',
    'direccion_cliente',
    'template_id',
    'template_version',
    'cuit_emisor',
    'punto_venta',
    'tipo_comprobante',
    'numero_comprobante',
    'cae',
    'vencimiento_cae',
    'condicion_venta',
    'datos_pdf',
  ],
  'invoice_items': [..._invoiceItemHeaders, 'product_id', 'sku'],
};

const tableHeaders = workspaceHeadersV5;

const catalogTables = ['clients', 'products', 'templates'];

typedef BackupCatalog = ({
  Map<String, List<List<String>>> rows,
  Map<String, Set<String>> deleted,
});

const pendingHeader = <String>[
  'operation_id',
  'device_id',
  'entity_type',
  'entity_id',
  'operation',
  'base_revision',
  'payload_json',
  'created_at',
  'status',
  'attempts',
  'last_error',
];
