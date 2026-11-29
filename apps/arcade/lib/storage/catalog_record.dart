import 'dart:convert';

import '../workspace.dart';

final _legacyProductFile = RegExp(r'^[0-9]+\.json$');
final _taxId = RegExp(r'^[0-9]{11}$');
final catalogRecordFile = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.json$',
);

bool isCatalogRecordFile(String table, String name) =>
    catalogRecordFile.hasMatch(name) ||
    (table == 'products' && _legacyProductFile.hasMatch(name)) ||
    (table == 'clients' &&
        name.endsWith('.json') &&
        _taxId.hasMatch(name.substring(0, name.length - 5)));

List<String> canonicalCatalogRow(String table, List<String> row) {
  if (table != 'clients' || row[2] == 'grupo') return row;
  final taxId = row[2].replaceAll(RegExp(r'[\s-]'), '');
  if (!_taxId.hasMatch(taxId)) {
    throw const WorkspaceFailure('Hay un cliente sin CUIT/CUIL válido.');
  }
  return row[0] == taxId && row[2] == taxId
      ? row
      : [taxId, row[1], taxId, ...row.skip(3)];
}

bool isCatalogCustomer(String table, List<String> row) =>
    table == 'clients' && row[2] != 'grupo';

Map<String, Object?> catalogRecord(String table, List<String> row) {
  row = canonicalCatalogRow(table, row);
  if (table == 'clients' && row[2] == 'grupo') {
    final path = jsonDecode(row[6]);
    if (path is! List ||
        path.isEmpty ||
        path.last != row[1] ||
        row.skip(3).take(3).any((value) => value.isNotEmpty) ||
        row.skip(7).any((value) => value.isNotEmpty)) {
      throw const WorkspaceFailure('Hay un grupo con datos incompatibles.');
    }
    return {'id': row[0], 'group': path};
  }
  return switch (table) {
    'clients' => {
      'tax_id': row[0],
      'name': row[1],
      if (row[3].isNotEmpty) 'address': row[3],
      if (row[4].isNotEmpty) 'email': row[4],
      if (row[5].isNotEmpty) 'mobile': row[5],
      if (row[6].isNotEmpty) 'group_id': row[6],
      if (row.elementAtOrNull(7)?.isNotEmpty ?? false) 'gender': row[7],
      if (row.elementAtOrNull(8)?.isNotEmpty ?? false) 'title': row[8],
      if (row.elementAtOrNull(9)?.isNotEmpty ?? false) 'time_zone': row[9],
      if (row.elementAtOrNull(10)?.isNotEmpty ?? false) 'first_name': row[10],
      if (row.elementAtOrNull(11)?.isNotEmpty ?? false) 'last_name': row[11],
      if (row.elementAtOrNull(12)?.isNotEmpty ?? false) 'person_type': row[12],
    },
    'products' when row[2] == 'grupo' => {'id': row[0], 'group_name': row[1]},
    'products' => {
      'id': row[0],
      'description': row[1],
      'unit_price': row[2],
      'currency': 'ARS',
      if (row[3].isNotEmpty) 'sku': row[3],
      if (row.elementAtOrNull(4)?.isNotEmpty ?? false) 'group_id': row[4],
    },
    'templates' => {
      'id': row[0],
      'name': row[1],
      'version': row[2],
      'configuration': jsonDecode(row[3]),
      if (row[4].isNotEmpty) 'logo_hash': row[4],
      if (row[5].isNotEmpty) 'signature_hash': row[5],
    },
    _ => throw ArgumentError.value(table),
  };
}

List<String> readCatalogRecord(String table, Object? data) {
  const failure = WorkspaceFailure(
    'Hay un registro JSON de catálogo inválido.',
  );
  if (data is! Map<String, dynamic>) throw failure;
  String field(String key, {bool optional = false}) {
    final value = data[key];
    if (optional && value == null) return '';
    if (value is! String || (!optional && value.isEmpty)) throw failure;
    return value;
  }

  List<String> group() {
    final value = data['group'];
    if (value == null) return [];
    if (value is! List ||
        value.length > 3 ||
        value.any((part) => part is! String || part.isEmpty)) {
      throw failure;
    }
    return value.cast<String>();
  }

  List<String> customer() {
    final path = group();
    if (!data.containsKey('tax_id')) {
      if (path.isEmpty) throw failure;
      return [
        field('id'),
        path.last,
        'grupo',
        '',
        '',
        '',
        jsonEncode(path),
        '',
        '',
        '',
        '',
        '',
        '',
      ];
    }
    final taxId = field('tax_id');
    if (!_taxId.hasMatch(taxId)) throw failure;
    return [
      taxId,
      field('name'),
      taxId,
      field('address', optional: true),
      field('email', optional: true),
      field('mobile', optional: true),
      field('group_id', optional: true),
      field('gender', optional: true),
      field('title', optional: true),
      field('time_zone', optional: true),
      field('first_name', optional: true),
      field('last_name', optional: true),
      field('person_type', optional: true),
    ];
  }

  return switch (table) {
    'clients' => customer(),
    'products' when data.containsKey('group_name') => [
      field('id'),
      field('group_name'),
      'grupo',
      '',
      '',
    ],
    'products' when data['currency'] == 'ARS' => [
      field('id'),
      field('description'),
      field('unit_price'),
      field('sku', optional: true),
      field('group_id', optional: true),
    ],
    'templates' when data.containsKey('configuration') => [
      field('id'),
      field('name'),
      field('version'),
      jsonEncode(data['configuration']),
      field('logo_hash', optional: true),
      field('signature_hash', optional: true),
    ],
    _ => throw failure,
  };
}

String encodeCatalogRecord(String table, List<String> row) =>
    jsonEncode(catalogRecord(table, row));

List<List<String>> canonicalCatalogRows(
  String table,
  Iterable<List<String>> rows,
) {
  final result = <String, List<String>>{};
  for (final row in rows) {
    final canonical = canonicalCatalogRow(table, row);
    final prior = result[canonical.first];
    if (prior != null &&
        encodeCatalogRecord(table, prior) !=
            encodeCatalogRecord(table, canonical)) {
      throw WorkspaceFailure(
        'Hay registros distintos con la misma identidad en $table.',
      );
    }
    result[canonical.first] = canonical;
  }
  return result.values.toList();
}
