import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:path/path.dart' as p;

import '../workspace.dart';
import 'catalog_record.dart';
import 'catalog_sync.dart';
import 'csv_schema.dart';

typedef WorkspaceRows = Map<String, List<List<String>>>;
typedef MigrationResult = ({
  WorkspaceRows rows,
  List<CatalogConflict> conflicts,
});

const _headers7 = {...tableHeaders, 'pending_changes': pendingHeader};
const _headers6 = {...workspaceHeadersV6, 'pending_changes': pendingHeader};
const _headers5 = {...workspaceHeadersV5, 'pending_changes': pendingHeader};
final _headers4 = {
  ..._headers5,
  'products': workspaceHeadersV5['products']!.take(4).toList(),
};
final _headers3 = {
  ..._headers4,
  'clients': workspaceHeadersV5['clients']!.take(4).toList(),
  'invoices': workspaceHeadersV5['invoices']!.take(18).toList(),
};
final _headers2 = {
  ..._headers3,
  'invoices': workspaceHeadersV5['invoices']!.take(17).toList(),
};
final _headers1 = {
  ..._headers2,
  'templates': workspaceHeadersV5['templates']!.take(4).toList(),
  'clients': ['id', 'name'],
  'products': ['id', 'name', 'unit_price_ars'],
  'invoices': workspaceHeadersV5['invoices']!.take(7).toList(),
  'invoice_items': workspaceHeadersV5['invoice_items']!.take(6).toList(),
};

typedef _Step = ({
  int to,
  Map<String, List<String>> source,
  Map<String, List<String>> target,
  Map<String, Map<String, String>> renamed,
  List<String> Function(String table, Object? record)? readCatalog,
  MigrationResult Function(
    WorkspaceRows rows,
    List<CatalogConflict> conflicts,
    int originalVersion,
  )?
  transform,
});

final _equivalences = <int, _Step>{
  1: (
    to: 2,
    source: _headers1,
    target: _headers2,
    readCatalog: null,
    transform: null,
    renamed: {
      'clients': {'nombre_completo': 'name'},
      'products': {
        'descripcion': 'name',
        'precio_iva_incluido_ars': 'unit_price_ars',
      },
    },
  ),
  2: (
    to: 3,
    source: _headers2,
    target: _headers3,
    renamed: {},
    readCatalog: null,
    transform: null,
  ),
  3: (
    to: 4,
    source: _headers3,
    target: _headers4,
    renamed: {},
    readCatalog: null,
    transform: null,
  ),
  4: (
    to: 5,
    source: _headers4,
    target: _headers5,
    renamed: {},
    readCatalog: _readSchema4Record,
    transform: _migrateSchema4To5,
  ),
  5: (
    to: 6,
    source: _headers5,
    target: _headers6,
    renamed: {},
    readCatalog: _readSchema5Record,
    transform: null,
  ),
  6: (
    to: 7,
    source: _headers6,
    target: _headers7,
    renamed: {},
    readCatalog: _readSchema6Record,
    transform: null,
  ),
};

Never _conflict(String reason) => throw WorkspaceFailure(
  'No se pudo migrar la copia local. $reason Se conservaron los datos originales.',
);

Future<MigrationResult> migrateWorkspace(
  Directory directory,
  Object? version,
  List<CatalogConflict> conflicts,
  Csv codec,
) async {
  final plan = <_Step>[];
  if (version is! int || version < 1 || version >= workspaceSchemaVersion) {
    _conflict('La versión del esquema no es compatible.');
  }
  var current = version;
  while (current != workspaceSchemaVersion) {
    final step = _equivalences[current];
    if (step == null || step.to != current + 1) {
      _conflict('La versión del esquema no es compatible.');
    }
    plan.add(step);
    current = step.to;
  }

  File file(String filename) => File(p.join(directory.path, filename));
  var rows = <String, List<List<String>>>{};
  final firstStep = plan.first;
  for (final entry in firstStep.source.entries) {
    final table = entry.key;
    final header = entry.value;
    final csv = file('$table.csv');
    final json = file('$table.json');
    final hasCsv = await csv.exists();
    final hasJson = catalogTables.contains(table) && await json.exists();
    if (hasCsv == hasJson) {
      _conflict('No hay un formato único para la tabla $table.');
    }
    if (hasJson) {
      final readCatalog = firstStep.readCatalog;
      if (readCatalog == null) {
        _conflict('La tabla $table tiene un formato inesperado.');
      }
      final records = jsonDecode(await json.readAsString()) as List;
      rows[table] = [for (final record in records) readCatalog(table, record)];
      continue;
    }
    final decoded = codec.decode(await csv.readAsString());
    final actual = decoded.firstOrNull;
    final shortInvoice =
        version == 4 &&
        table == 'invoices' &&
        jsonEncode(actual) ==
            jsonEncode(header.take(header.length - 1).toList());
    if (actual == null ||
        (!shortInvoice && jsonEncode(actual) != jsonEncode(header)) ||
        decoded.skip(1).any((row) => row.length != actual.length)) {
      _conflict('Las columnas de $table no coinciden con el esquema guardado.');
    }
    rows[table] = [
      for (final row in decoded.skip(1))
        [...row.cast<String>(), if (shortInvoice) ''],
    ];
  }

  for (final step in plan) {
    List<String> project(String table, List<String> row) {
      final from = step.source[table];
      final to = step.target[table];
      if (from == null || to == null || row.length != from.length) {
        _conflict('Un registro de $table tiene columnas incompatibles.');
      }
      final values = Map.fromIterables(from, row);
      return [
        for (final field in to)
          values[step.renamed[table]?[field] ?? field] ?? '',
      ];
    }

    for (final table in step.source.keys.where(
      (table) => table != 'pending_changes',
    )) {
      rows[table] = [for (final row in rows[table]!) project(table, row)];
    }
    for (final operation in rows['pending_changes']!) {
      final table = operation[2];
      final from = step.source[table];
      if (table == 'pending_changes' || from == null) {
        _conflict('Hay un cambio pendiente de una tabla desconocida.');
      }
      final payload = jsonDecode(operation[6]) as Map<String, dynamic>;
      if (payload.keys.any((key) => !from.contains(key))) {
        _conflict('Un cambio pendiente de $table tiene campos incompatibles.');
      }
      final row = project(table, [
        for (final field in from) payload[field] as String? ?? '',
      ]);
      if (row.first != operation[3]) {
        _conflict('Un cambio pendiente de $table tiene una identidad ambigua.');
      }
      operation[6] = jsonEncode(Map.fromIterables(step.target[table]!, row));
    }
    conflicts = [
      for (final conflict in conflicts)
        _mapConflict(conflict, (row) => project(conflict.table, row)),
    ];
    if (step.transform case final transform?) {
      final migrated = transform(rows, conflicts, version);
      rows = migrated.rows;
      conflicts = migrated.conflicts;
    }
  }

  return (rows: rows, conflicts: conflicts);
}

List<String> _readSchema6Record(String table, Object? value) {
  final row = readCatalogRecord(table, value);
  if (table == 'clients') {
    // Only the migration needs the old column position.
    row.insert(9, '');
  }
  return row;
}

List<String> _readSchema5Record(String table, Object? value) {
  final row = readCatalogRecord(table, value);
  if (table != 'clients') return row;
  final oldLength = _headers5[table]!.length;
  if ((value as Map)['time_zone'] case final Object zone when zone != '') {
    _conflict('Un cliente contiene campos de un esquema más reciente.');
  }
  if (row.skip(oldLength).any((field) => field.isNotEmpty)) {
    _conflict('Un cliente contiene campos de un esquema más reciente.');
  }
  return row.take(oldLength).toList();
}

List<String> _readSchema4Record(String table, Object? value) {
  final row = _readSchema5Record(table, value);
  if (table == 'products') return row.take(4).toList();
  if (table == 'clients' && row[2] != 'grupo') {
    final record = value as Map<String, dynamic>;
    if (record.containsKey('group_id')) {
      _conflict('Un cliente tiene un grupo de un esquema distinto.');
    }
    if (record['group'] case final List<Object?> path when path.isNotEmpty) {
      row[6] = jsonEncode(path);
    }
  }
  return row;
}

CatalogConflict _mapConflict(
  CatalogConflict conflict,
  List<String> Function(List<String>) convert,
) => CatalogConflict(
  table: conflict.table,
  local: convert(conflict.local),
  localDeleted: conflict.localDeleted,
  remote: conflict.remote.map(convert).toList(),
  base: conflict.base,
  modifiedAt: conflict.modifiedAt,
);

MigrationResult _migrateSchema4To5(
  WorkspaceRows rows,
  List<CatalogConflict> conflicts,
  int originalVersion,
) {
  final groups = <String, String>{};
  final clientIds = <String, String>{};
  final originalClientIds = <String, String>{};

  String groupKey(String raw) {
    final path = jsonDecode(raw);
    if (path is! List ||
        path.isEmpty ||
        path.length > 3 ||
        path.any((part) => part is! String || part.isEmpty)) {
      _conflict('Hay una ruta de grupo de clientes inválida.');
    }
    return jsonEncode(path);
  }

  for (final row in rows['clients']!) {
    if (row[2] != 'grupo') continue;
    final key = groupKey(row[6]);
    if (groups.putIfAbsent(key, () => row.first) != row.first) {
      _conflict('Dos grupos de clientes tienen la misma ruta.');
    }
  }

  List<String> convert(String table, List<String> row) {
    if (table != 'clients' || row[2] == 'grupo') return row;
    final before = row.first;
    if (originalVersion == 1 && row[2].isEmpty) {
      if (!RegExp(r'^[0-9]{11}$').hasMatch(before)) {
        _conflict('Un cliente del esquema 1 carece de CUIT/CUIL.');
      }
      row[2] = before;
    }
    final client = canonicalCatalogRow(table, row);
    if (clientIds.putIfAbsent(before, () => client.first) != client.first) {
      _conflict('Un cliente tiene más de una identidad fiscal.');
    }
    if (originalClientIds.putIfAbsent(client.first, () => before) != before) {
      _conflict('Dos identidades de clientes corresponden al mismo CUIT/CUIL.');
    }
    if (client[6].isNotEmpty) {
      client[6] =
          groups[groupKey(client[6])] ??
          _conflict('Un cliente apunta a un grupo que falta.');
    }
    return client;
  }

  for (final table in rows.keys.toList()) {
    final ids = <String>{};
    rows[table] = [for (final row in rows[table]!) convert(table, row)];
    for (final row in rows[table]!) {
      if (row.first.isEmpty || !ids.add(row.first)) {
        _conflict('Hay identidades duplicadas o vacías en $table.');
      }
      if (catalogTables.contains(table)) catalogRecord(table, row);
    }
  }

  for (final operation in rows['pending_changes']!) {
    final table = operation[2];
    final header = _headers5[table]!;
    final payload = jsonDecode(operation[6]) as Map<String, dynamic>;
    final row = convert(table, [
      for (final field in header) payload[field] as String,
    ]);
    if (operation[3] != row.first &&
        operation[5].isNotEmpty &&
        operation[5] != '-' &&
        operation[8] != 'confirmed') {
      _conflict(
        'Un cambio pendiente de $table apunta a una identidad anterior.',
      );
    }
    operation[3] = row.first;
    operation[6] = jsonEncode(Map.fromIterables(header, row));
    // Use the normal Drive comparison instead of the shortcut for newly created IDs.
    if (catalogTables.contains(table) && operation[4] == 'alta') {
      operation[4] = 'modificacion';
      if (operation[5].isEmpty) operation[5] = '-';
    }
  }

  final migratedConflicts = [
    for (final conflict in conflicts)
      _mapConflict(conflict, (row) => convert(conflict.table, row)),
  ];
  for (final row in rows['invoices']!) {
    row[1] = clientIds[row[1]] ?? row[1];
  }
  final invoiceHeader = _headers5['invoices']!;
  for (final operation in rows['pending_changes']!) {
    if (operation[2] != 'invoices') continue;
    final payload = jsonDecode(operation[6]) as Map<String, dynamic>;
    final clientId = payload['client_id'] as String;
    payload['client_id'] = clientIds[clientId] ?? clientId;
    operation[6] = jsonEncode({
      for (final field in invoiceHeader) field: payload[field],
    });
  }
  return (rows: rows, conflicts: migratedConflicts);
}
