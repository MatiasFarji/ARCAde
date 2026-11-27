import 'dart:convert';

import '../workspace.dart';
import 'csv_schema.dart';

typedef InvoiceRecord = ({List<String> invoice, List<List<String>> items});

final invoiceRecordFile = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.json$',
);

const invoiceRecordVersion = 3;

String invoiceLineStorageKey(String invoiceId, int index) =>
    '$invoiceId:$index';

String _storedCurrency(String value) => value == 'PES' ? 'ARS' : value;

Map<String, String> _fiscalDefaults(Map<String, dynamic> invoice) {
  final timestamp = DateTime.tryParse(invoice['created_at'] as String? ?? '');
  final date = timestamp?.toUtc().subtract(const Duration(hours: 3));
  final taxId = (invoice['cuit_cuil_cliente'] as String? ?? '').trim();
  return {
    'Resultado': 'A',
    'CodAutorizacion': invoice['cae'] as String? ?? '',
    'PtoVta': invoice['punto_venta'] as String? ?? '',
    'CbteTipo': invoice['tipo_comprobante'] as String? ?? '',
    'CbteDesde': invoice['numero_comprobante'] as String? ?? '',
    'CbteHasta': invoice['numero_comprobante'] as String? ?? '',
    if (date != null)
      'CbteFch': date.toIso8601String().substring(0, 10).replaceAll('-', ''),
    'FchVto': invoice['vencimiento_cae'] as String? ?? '',
    'DocTipo': taxId.isEmpty ? '99' : '80',
    'DocNro': taxId.isEmpty ? '0' : taxId,
    'ImpTotal': invoice['subtotal'] as String? ?? '',
    'MonId': invoice['currency'] as String? ?? '',
  };
}

void _flattenFiscal(Map<String, dynamic> invoice, Map<String, String> fiscal) {
  final receiverAddress = fiscal.remove('ReceiverAddress');
  if (receiverAddress != null) invoice['direccion_cliente'] = receiverAddress;
  final currency = fiscal['MonId'];
  if (currency != null) {
    invoice['currency'] = _storedCurrency(currency);
    fiscal['MonId'] = invoice['currency'] as String;
  }
  final defaults = _fiscalDefaults(invoice);
  fiscal.removeWhere((key, value) => defaults[key] == value);
  for (final key in fiscal.keys.toList()..sort()) {
    if (tableHeaders['invoices']!.contains(key) ||
        key == 'has_fiscal_details') {
      throw const WorkspaceFailure(
        'Un dato fiscal del comprobante es inválido.',
      );
    }
    invoice[key] = fiscal[key];
  }
  invoice['has_fiscal_details'] = true;
}

String encodeInvoiceRecord(InvoiceRecord record) {
  Map<String, Object?> fields(String table, List<String> row) => {
    for (final (index, name) in tableHeaders[table]!.indexed)
      if (row[index].isNotEmpty &&
          (table != 'invoice_items' || (name != 'id' && name != 'invoice_id')))
        name: row[index],
  };
  final invoice = fields('invoices', record.invoice);
  if (invoice['currency'] case final String currency) {
    invoice['currency'] = _storedCurrency(currency);
  }
  if (invoice.remove('datos_pdf') case final String snapshot) {
    final fiscal = Map<String, String>.from(jsonDecode(snapshot) as Map);
    if (fiscal.isNotEmpty) _flattenFiscal(invoice, fiscal);
  }
  if (record.items.any((item) => item[1] != record.invoice.first)) {
    throw const WorkspaceFailure('Un renglón pertenece a otro comprobante.');
  }
  return jsonEncode({
    'schema_version': invoiceRecordVersion,
    'invoice': invoice,
    'items': [for (final row in record.items) fields('invoice_items', row)],
  });
}

InvoiceRecord decodeInvoiceRecord(String content) {
  const failure = WorkspaceFailure('Hay un comprobante JSON inválido.');
  List<String> row(
    String table,
    Object? value, {
    String? invoiceId,
    int? index,
  }) {
    if (value is! Map<String, dynamic>) throw failure;
    return [
      for (final name in tableHeaders[table]!)
        if (invoiceId != null && name == 'invoice_id')
          invoiceId
        else if (invoiceId != null && name == 'id')
          invoiceLineStorageKey(invoiceId, index!)
        else
          switch (value[name]) {
            null => '',
            String text => text,
            _ => throw failure,
          },
    ];
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(content);
  } on FormatException {
    throw failure;
  }
  if (decoded is! Map<String, dynamic> ||
      decoded['schema_version'] != invoiceRecordVersion ||
      decoded['items'] is! List) {
    throw failure;
  }
  final rawInvoice = decoded['invoice'];
  if (rawInvoice is! Map<String, dynamic> ||
      rawInvoice.containsKey('datos_pdf')) {
    throw failure;
  }
  final invoice = row('invoices', rawInvoice);
  if (rawInvoice['has_fiscal_details'] == true) {
    final columns = tableHeaders['invoices']!;
    final fiscal = _fiscalDefaults({
      for (final (index, name) in columns.indexed) name: invoice[index],
    });
    for (final field in rawInvoice.entries) {
      if (columns.contains(field.key) || field.key == 'has_fiscal_details') {
        continue;
      }
      if (field.value is! String) throw failure;
      fiscal[field.key] = field.value as String;
    }
    invoice[columns.indexOf('datos_pdf')] = jsonEncode(fiscal);
  }
  final items = [
    for (final (index, value) in (decoded['items'] as List).indexed)
      row('invoice_items', value, invoiceId: invoice.first, index: index),
  ];
  if (invoice.first.isEmpty || invoice[3] != 'authorized') throw failure;
  return (invoice: invoice, items: items);
}
