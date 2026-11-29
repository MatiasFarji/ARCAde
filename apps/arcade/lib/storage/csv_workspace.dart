import 'dart:convert';
import 'dart:io';

import 'package:billing_domain/billing_domain.dart';
import 'package:csv/csv.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../workspace.dart';
import '../email_templates.dart';
import 'csv_schema.dart';
import 'workspace_migrations.dart';
import 'catalog_record.dart';
import 'catalog_sync.dart';
import 'billing_statistics_csv.dart';
import 'issued_invoice_row.dart';
import 'invoice_record.dart';

/// Each committed directory contains a consistent set of local records.
/// A rename publishes a full snapshot, including its pending operations.
final class CsvWorkspace implements DraftRepository {
  CsvWorkspace(this.root);

  final Directory root;
  static final _codec = Csv(
    fieldDelimiter: ',',
    dynamicTyping: false,
    autoDetect: false,
  );
  static const _uuid = Uuid();
  static const _headers = {...tableHeaders, 'pending_changes': pendingHeader};
  static final _committedName = RegExp(r'^snapshot_[0-9]{12}$');
  static final _operations = <String, Future<void>>{};

  Future<void> initialize() => _withLock(() async {
    if ((await _snapshots()).isEmpty) {
      await _commit(1, {
        for (final table in _headers.keys) table: [],
      }, _uuid.v4());
    } else {
      await _readCurrent();
    }
  });

  Future<void> clearCsvFiles() => _withLock(() async {
    final previous = await _snapshots();
    final next = previous.isEmpty
        ? 1
        : int.parse(p.basename(previous.last.path).substring(9)) + 1;
    await _commit(
      next,
      {for (final table in _headers.keys) table: []},
      _uuid.v4(),
      retainPrevious: false,
    );
    final index = File(p.join(root.path, 'issued_invoices.csv'));
    if (await index.exists()) await index.delete();
    final revision = File('${index.path}.revision');
    if (await revision.exists()) await revision.delete();
    await for (final entry in root.list(followLinks: false)) {
      if (entry is Directory && p.basename(entry.path).startsWith('.issued-')) {
        await entry.delete(recursive: true);
      }
    }
  });

  @override
  Future<List<InvoiceDraft>> list() => _withLock(() async {
    final snapshot = await _readCurrent();
    final items = <String, List<List<String>>>{};
    for (final row in snapshot.rows['invoice_items']!) {
      (items[row[1]] ??= []).add(row);
    }
    return [
      for (final row in snapshot.rows['invoices']!.reversed)
        if (row[3] == 'draft') _readDraft(row, items[row[0]]),
    ];
  });

  Future<List<Client>> clients() => _withLock(() async {
    final snapshot = await _readCurrent();
    final rows = snapshot.rows['clients']!;
    final groups = {
      for (final row in rows)
        if (_isGroup(row)) row.first: _groupPath(row),
    };
    return [
      for (final row in rows)
        if (!_isGroup(row))
          Client(
            id: row[0],
            name: row[1],
            taxId: _optional(row[2]),
            address: _optional(row[3]),
            email: _optional(row[4]),
            mobile: _optional(row[5]),
            group: groups[row[6]] ?? const [],
            gender: ClientGender.values
                .where((gender) => gender.name == row[7])
                .firstOrNull,
            title: _optional(row[8]),
            timeZone: _optional(row[9]),
            firstName: _optional(row[10]),
            lastName: _optional(row[11]),
            personType: ClientPersonType.values
                .where((type) => type.name == row[12])
                .firstOrNull,
          ),
    ];
  });

  static bool _isGroup(List<String> row) => row[2] == 'grupo';

  static List<String> _groupPath(List<String> row) =>
      row[6].isEmpty ? const [] : (jsonDecode(row[6]) as List).cast<String>();

  Future<List<List<String>>> clientGroups() => _withLock(() async {
    final snapshot = await _readCurrent();
    return [
      for (final row in snapshot.rows['clients']!)
        if (_isGroup(row)) _groupPath(row),
    ];
  });

  Future<Map<String, String>> clientGroupNames() => _withLock(() async {
    final snapshot = await _readCurrent();
    return {
      for (final row in snapshot.rows['clients']!)
        if (_isGroup(row)) row.first: _groupPath(row).join(' / '),
    };
  });

  Future<void> addClientGroup(List<String> path) => _update((snapshot, time) {
    final group = path.map((name) => name.trim()).toList();
    if (group.isEmpty ||
        group.length > 3 ||
        group.any((name) => name.isEmpty || name.length > 50)) {
      throw const WorkspaceFailure(
        'Usá nombres de hasta 50 caracteres y un máximo de tres niveles.',
      );
    }
    final parent = group.take(group.length - 1).toList();
    _requireGroup(snapshot, parent);
    final key = jsonEncode(group.map((name) => name.toLowerCase()).toList());
    final duplicate = snapshot.rows['clients']!.any(
      (row) =>
          _isGroup(row) &&
          jsonEncode(
                _groupPath(row).map((name) => name.toLowerCase()).toList(),
              ) ==
              key,
    );
    if (duplicate)
      throw const WorkspaceFailure('Ya existe un grupo con ese nombre.');
    _add(snapshot, 'clients', [
      _uuid.v7(),
      group.last,
      'grupo',
      '',
      '',
      '',
      jsonEncode(group),
      '',
      '',
      '',
      '',
      '',
      '',
    ], time);
  });

  String _requireGroup(_Snapshot snapshot, List<String> group) {
    if (group.isEmpty) return '';
    final key = jsonEncode(group);
    return snapshot.rows['clients']!
            .where((row) => _isGroup(row) && row[6] == key)
            .firstOrNull
            ?.first ??
        (throw const WorkspaceFailure('El grupo elegido ya no existe.'));
  }

  Future<void> updateClient(Client client) => _update((snapshot, time) {
    final row = snapshot.rows['clients']!
        .where(
          (row) =>
              !_isGroup(row) &&
              row[0] == client.id &&
              _optional(row[2]) == client.taxId,
        )
        .firstOrNull;
    if (row == null) throw const WorkspaceFailure('El cliente ya no existe.');
    final groupId = _requireGroup(snapshot, client.group);
    final previous = [...row];
    row.setRange(0, row.length, _clientRow(client, row[0], row[2], groupId));
    _queue(snapshot, 'clients', row, time, 'modificacion', previous: previous);
  });

  Future<void> deleteClient(String id) => _update((snapshot, time) {
    final clients = snapshot.rows['clients']!;
    final index = clients.indexWhere((row) => row[0] == id && !_isGroup(row));
    if (index >= 0) {
      final deleted = clients.removeAt(index);
      _queue(snapshot, 'clients', deleted, time, 'baja', previous: deleted);
    }
  });

  static List<String> _clientRow(
    Client client,
    String id,
    String taxId,
    String groupId,
  ) {
    final name = client.name.trim();
    if (name.isEmpty)
      throw const WorkspaceFailure('Ingresá el nombre del cliente.');
    return [
      id,
      name,
      taxId,
      client.address?.trim() ?? '',
      client.email?.trim() ?? '',
      client.mobile?.trim() ?? '',
      groupId,
      client.gender?.name ?? '',
      client.title?.trim() ?? '',
      client.timeZone?.trim() ?? '',
      client.firstName?.trim() ?? '',
      client.lastName?.trim() ?? '',
      client.personType?.name ?? '',
    ];
  }

  DocumentTemplate? _parseTemplate(List<String> row) {
    final Object? configuration;
    try {
      configuration = jsonDecode(row[3]);
    } on FormatException {
      return null;
    }
    if (configuration case {
      'kind': final String kind,
      'subject': final String subject,
      'body': final String body,
    }) {
      final type = TemplateKind.values
          .where((value) => value.name == kind)
          .firstOrNull;
      if (type != null) {
        return (
          id: row[0],
          kind: type,
          label: row[1],
          subject: subject,
          body: body,
        );
      }
    }
    return null;
  }

  Future<List<DocumentTemplate>> templates() => _withLock(() async {
    final snapshot = await _readCurrent();
    return snapshot.rows['templates']!.map(_parseTemplate).nonNulls.toList();
  });

  Future<void> saveTemplate(DocumentTemplate template) => _update((
    snapshot,
    time,
  ) {
    final alias = template.label.trim();
    final subject = template.subject.trim();
    final body = template.body.trim();
    if (alias.isEmpty ||
        alias.length > 80 ||
        subject.length > 150 ||
        (template.kind == TemplateKind.email && subject.isEmpty) ||
        body.isEmpty ||
        body.length > 5000) {
      throw const WorkspaceFailure(
        'Revisá el alias y el contenido de la plantilla.',
      );
    }
    final rows = snapshot.rows['templates']!;
    if (rows.any((row) {
      final entry = _parseTemplate(row);
      return entry != null &&
          entry.id != template.id &&
          entry.kind == template.kind &&
          entry.label.toLowerCase() == alias.toLowerCase();
    })) {
      throw const WorkspaceFailure('Ya existe una plantilla con ese alias.');
    }
    final defaultId = defaultTemplateId(template.kind);
    if (defaultId != null &&
        template.id != defaultId &&
        alias.toLowerCase() == 'default' &&
        !rows.any((row) => row.first == defaultId)) {
      throw const WorkspaceFailure('Ya existe una plantilla con ese alias.');
    }
    final index = rows.indexWhere((row) => row.first == template.id);
    final existing = index < 0 ? null : _parseTemplate(rows[index]);
    if (isDefaultTemplate(template.id) && template.id != defaultId ||
        template.id.isNotEmpty &&
            !isDefaultTemplate(template.id) &&
            (existing == null || existing.kind != template.kind)) {
      throw const WorkspaceFailure('La plantilla ya no está disponible.');
    }
    final row = [
      template.id.isEmpty ? _uuid.v7() : template.id,
      alias,
      if (index < 0) '1' else '${(int.tryParse(rows[index][2]) ?? 0) + 1}',
      jsonEncode({
        'kind': template.kind.name,
        'subject': subject,
        'body': body,
      }),
      if (index < 0) '' else rows[index][4],
      if (index < 0) '' else rows[index][5],
    ];
    if (index < 0) {
      _add(snapshot, 'templates', row, time);
    } else {
      final previous = rows[index];
      rows[index] = row;
      _queue(
        snapshot,
        'templates',
        row,
        time,
        'modificacion',
        previous: previous,
      );
    }
  });

  Future<void> deleteTemplate(String id) => _update((snapshot, time) {
    if (isDefaultTemplate(id)) {
      throw const WorkspaceFailure('La plantilla Default se puede editar.');
    }
    final rows = snapshot.rows['templates']!;
    final index = rows.indexWhere(
      (row) => row.first == id && _parseTemplate(row) != null,
    );
    if (index >= 0) {
      final deleted = rows.removeAt(index);
      _queue(snapshot, 'templates', deleted, time, 'baja', previous: deleted);
    }
  });

  Future<Map<String, String>> productGroups() => _withLock(() async {
    final snapshot = await _readCurrent();
    return {
      for (final row in snapshot.rows['products']!)
        if (row[2] == 'grupo') row.first: row[1],
    };
  });

  Future<void> addProductGroup(String name) => _update((snapshot, time) {
    name = name.trim();
    if (name.isEmpty || name.length > 50) {
      throw const WorkspaceFailure('Ingresá un nombre de hasta 50 caracteres.');
    }
    if (snapshot.rows['products']!.any(
      (row) => row[2] == 'grupo' && row[1].toLowerCase() == name.toLowerCase(),
    )) {
      throw const WorkspaceFailure('Ya existe un grupo con ese nombre.');
    }
    _add(snapshot, 'products', [_uuid.v7(), name, 'grupo', '', ''], time);
  });

  Future<List<Product>> products() => _withLock(() async {
    final snapshot = await _readCurrent();
    final groups = {
      for (final row in snapshot.rows['products']!)
        if (row[2] == 'grupo') row.first: row[1],
    };
    return [
      for (final row in snapshot.rows['products']!)
        if (row[2] != 'grupo')
          Product(
            id: row[0],
            description: row[1],
            unitPrice: Money.tryParse(row[2])!,
            sku: _optional(row[3]),
            groupId: _optional(row[4]),
            groupName: groups[row[4]],
          ),
    ];
  });

  Future<void> addProduct(
    String description,
    Money price,
    String? sku, {
    String? groupId,
  }) => _update((snapshot, time) {
    final row = _productRow(
      snapshot,
      _uuid.v7(),
      description,
      price,
      sku,
      groupId,
    );
    _add(snapshot, 'products', row, time);
  });

  Future<void> updateProduct(Product product) => _update((snapshot, time) {
    final id = product.id.toString();
    final rows = snapshot.rows['products']!;
    final index = rows.indexWhere(
      (row) => row.first == id && row[2] != 'grupo',
    );
    if (index < 0) throw const WorkspaceFailure('El producto ya no existe.');
    final row = _productRow(
      snapshot,
      id,
      product.description,
      product.unitPrice,
      product.sku,
      product.groupId,
    );
    final previous = rows[index];
    rows[index] = row;
    _queue(snapshot, 'products', row, time, 'modificacion', previous: previous);
  });

  Future<void> deleteProduct(String id) => _update((snapshot, time) {
    final rows = snapshot.rows['products']!;
    final index = rows.indexWhere(
      (row) => row.first == id && row[2] != 'grupo',
    );
    if (index >= 0) {
      final deleted = rows.removeAt(index);
      _queue(snapshot, 'products', deleted, time, 'baja', previous: deleted);
    }
  });

  List<String> _productRow(
    _Snapshot snapshot,
    String id,
    String description,
    Money price,
    String? sku,
    String? groupId,
  ) {
    final name = description.trim();
    final code = sku?.trim() ?? '';
    if (name.isEmpty || name.length > 100) {
      throw const WorkspaceFailure(
        'Ingresá una descripción de hasta 100 caracteres.',
      );
    }
    if (code.isNotEmpty &&
        snapshot.rows['products']!.any(
          (row) =>
              row.first != id && row[3].toUpperCase() == code.toUpperCase(),
        )) {
      throw const WorkspaceFailure('Ya existe un producto con ese SKU.');
    }
    if (groupId != null &&
        !snapshot.rows['products']!.any(
          (row) => row.first == groupId && row[2] == 'grupo',
        )) {
      throw const WorkspaceFailure('El grupo elegido ya no existe.');
    }
    return [id, name, _decimal(price.cents, 2), code, groupId ?? ''];
  }

  Future<
    ({
      List<List<String>> rows,
      Map<String, List<String>?> changes,
      Set<String> operations,
      Map<String, CatalogChange> mutations,
      Map<String, String> operationKeys,
    })
  >
  catalogSyncSnapshot(String table) => _withLock(() async {
    final snapshot = await _readCurrent();
    final rows = snapshot.rows[table]!;
    final byId = {for (final row in rows) row.first: row};
    final pending = snapshot.rows['pending_changes']!.where(
      (row) => row[2] == table && row[8] != 'confirmed',
    );
    final latest = {for (final operation in pending) operation[3]: operation};
    final mutations = <String, CatalogChange>{};
    for (final operation in pending) {
      final id = operation[3];
      final row = byId[id];
      mutations.putIfAbsent(
        id,
        () => (
          row: row,
          local: row ?? _operationRow(table, latest[id]!),
          base: switch (operation[5]) {
            '-' => '',
            '' when operation[4] != 'alta' => null,
            final String baseline => baseline,
          },
          insert: operation[4] == 'alta' && !isDefaultTemplate(id),
        ),
      );
    }
    return (
      rows: rows,
      mutations: mutations,
      operationKeys: {
        for (final operation in pending) operation.first: operation[3],
      },
      changes: {for (final change in pending) change[3]: byId[change[3]]},
      operations: {for (final change in pending) change.first},
    );
  });

  Future<void> mergeCatalog(
    String table,
    List<List<String>> remote,
    Set<String> confirmed, {
    CatalogSyncResult? result,
  }) => _withLock(() async {
    final snapshot = await _readCurrent();
    final pending = snapshot.rows['pending_changes']!;
    pending.removeWhere(
      (row) => row[2] == table && confirmed.contains(row.first),
    );
    if (result != null) {
      for (final operation in pending) {
        if (operation[2] != table) continue;
        if (result.accepted[operation[3]] case final String base) {
          operation[5] = base.isEmpty ? '-' : base;
          operation[4] = 'modificacion';
        }
      }
    }
    final dirty = {
      for (final row in pending)
        if (row[2] == table && row[8] != 'confirmed') row[3],
    };
    final current = snapshot.rows[table]!;
    final merged = [
      for (final row in remote)
        if (!dirty.contains(row.first)) row,
      for (final row in current)
        if (dirty.contains(row.first)) row,
    ];
    final previousConflicts = snapshot.conflicts
        .where((conflict) => conflict.table == table)
        .toList();
    final conflictsChanged =
        result != null &&
        jsonEncode(
              previousConflicts.map((conflict) => conflict.toJson()).toList(),
            ) !=
            jsonEncode(
              result.conflicts.map((conflict) => conflict.toJson()).toList(),
            );
    if (conflictsChanged) {
      snapshot.conflicts
        ..removeWhere((conflict) => conflict.table == table)
        ..addAll(result.conflicts);
    }
    if (!conflictsChanged &&
        confirmed.isEmpty &&
        jsonEncode(current) == jsonEncode(merged))
      return;
    snapshot.rows[table] = merged;
    await _commit(
      snapshot.generation + 1,
      snapshot.rows,
      snapshot.deviceId,
      conflicts: snapshot.conflicts,
    );
  });

  List<String> _operationRow(String table, List<String> operation) {
    final payload = jsonDecode(operation[6]) as Map<String, dynamic>;
    return [for (final field in tableHeaders[table]!) payload[field] as String];
  }

  Future<List<CatalogConflict>> catalogConflicts() => _withLock(() async {
    final active = (await _snapshots()).lastOrNull;
    if (active == null) return [];
    final metadata = await _readMetadata(active);
    if (metadata['schema_version'] != workspaceSchemaVersion) {
      return (await _readCurrent()).conflicts;
    }
    return _catalogConflicts(metadata);
  });

  List<CatalogConflict> _catalogConflicts(Map<String, dynamic> metadata) => [
    for (final item in metadata['catalog_conflicts'] as List? ?? [])
      CatalogConflict.fromJson(item as Map<String, dynamic>),
  ];

  Future<Map<String, dynamic>> _readMetadata(Directory snapshot) async =>
      jsonDecode(
        await File(p.join(snapshot.path, 'metadata.json')).readAsString(),
      ) as Map<String, dynamic>;

  Future<void> resolveCatalogConflict(
    CatalogConflict conflict,
    List<String>? row,
  ) => _update((snapshot, time) {
    final current = snapshot.conflicts
        .where(
          (entry) => entry.table == conflict.table && entry.id == conflict.id,
        )
        .singleOrNull;
    if (current == null ||
        jsonEncode(current.toJson()) != jsonEncode(conflict.toJson())) {
      throw const WorkspaceFailure(
        'El registro cambió. Volvé a revisar las versiones.',
      );
    }
    final table = conflict.table;
    final rows = snapshot.rows[table]!;
    final operations = snapshot.rows['pending_changes']!;
    final latest = operations
        .where((op) => op[2] == table && op[3] == conflict.id)
        .lastOrNull;
    final local = rows.where((row) => row.first == conflict.id).singleOrNull;
    if (latest != null &&
        (conflict.localDeleted != (local == null) ||
            jsonEncode(local ?? _operationRow(table, latest)) !=
                jsonEncode(conflict.local))) {
      throw const WorkspaceFailure(
        'El registro cambió. Volvé a revisar las versiones.',
      );
    }
    if (row != null &&
        (row.first != conflict.id ||
            row.length != tableHeaders[table]!.length)) {
      throw const WorkspaceFailure(
        'La versión elegida no corresponde al registro.',
      );
    }
    operations.removeWhere((op) => op[2] == table && op[3] == conflict.id);
    rows.removeWhere((record) => record.first == conflict.id);
    if (row != null) rows.add(row);
    snapshot.conflicts.remove(current);
    _queue(
      snapshot,
      table,
      row ?? conflict.local,
      time,
      row == null ? 'baja' : 'modificacion',
      base: conflict.base,
    );
  });

  Future<BackupCatalog> backupCatalog() => _withLock(() async {
    final snapshot = await _readCurrent();
    final rows = {
      for (final table in catalogTables) table: snapshot.rows[table]!,
    };
    final deleted = {for (final table in catalogTables) table: <String>{}};
    for (final change in snapshot.rows['pending_changes']!) {
      if (change[4] == 'baja') deleted[change[2]]?.add(change[3]);
    }
    return (rows: rows, deleted: deleted);
  });

  Future<void> restoreCatalog(Map<String, List<List<String>>> tables) =>
      _update((snapshot, _) {
        for (final table in catalogTables) {
          snapshot.rows[table] = canonicalCatalogRows(table, tables[table]!);
        }
        snapshot.conflicts.clear();
        snapshot.rows['pending_changes']!.removeWhere(
          (row) => catalogTables.contains(row[2]),
        );
      });

  Future<int> pendingCount() => _withLock(() async {
    return (await _readCurrent()).rows['pending_changes']!
        .where((row) => row[8] != 'confirmed')
        .length;
  });

  Future<void> addClient(Client client) => _update(
    (snapshot, timestamp) => _storeClient(snapshot, client, timestamp),
  );

  Future<BillingHistory> billingHistory() => _withLock(() async {
    final snapshot = await _readCurrent();
    return (
      invoices: snapshot.rows['invoices']!,
      items: snapshot.rows['invoice_items']!,
    );
  });

  Future<({List<String> invoice, List<List<String>> items})?>
  issuedInvoiceDetails(String fiscalKey) => _withLock(() async {
    final snapshot = await _readCurrent();
    for (final row in snapshot.rows['invoices']!) {
      if (row[3] != 'authorized' ||
          IssuedInvoiceRow(row).invoice.key != fiscalKey) {
        continue;
      }
      return (
        invoice: row,
        items: snapshot.rows['invoice_items']!
            .where((item) => item[1] == row[0])
            .toList(),
      );
    }
    return null;
  });

  Future<List<String>> invoiceLineCodes(List<List<String>> items) async {
    final codes = [
      for (final item in items) item.elementAtOrNull(7)?.trim() ?? '',
    ];
    final missing = [
      for (final (index, item) in items.indexed)
        if (codes[index].isEmpty &&
            (item.elementAtOrNull(6)?.isNotEmpty ?? false))
          index,
    ];
    if (missing.isEmpty) return codes;
    final products = {
      for (final product in await this.products()) product.id: product.sku,
    };
    for (final index in missing) {
      codes[index] = products[items[index][6]]?.trim() ?? '';
    }
    return codes;
  }

  Future<String?> lastSaleTerms(String issuer, String taxId) =>
      _withLock(() async {
        final snapshot = await _readCurrent();
        return snapshot.rows['invoices']!.reversed
            .where(
              (row) =>
                  row[3] == 'authorized' &&
                  row[7] == taxId &&
                  row[11] == issuer &&
                  row[13] != '13',
            )
            .map((row) => _optional(row[17]))
            .nonNulls
            .firstOrNull;
      });

  Future<List<List<String>>> recordAuthorizedInvoice(
    List<String> invoice,
    List<List<String>> items,
    List<bool> updatePrices,
    String? draftId,
  ) => _withLock(() async {
    final snapshot = await _readCurrent();
    final invoices = snapshot.rows['invoices']!;
    final registered = snapshot.rows['invoice_items']!;
    if (invoices.any((row) => row[0] == invoice[0])) {
      return registered.where((item) => item[1] == invoice.first).toList();
    }
    final timestamp = DateTime.now().toUtc().toIso8601String();
    final stored = <List<String>>[];
    for (final (index, row) in items.indexed) {
      if (creditSourceTypes.containsKey(int.tryParse(invoice[13]))) {
        stored.add(row);
        continue;
      }
      final product = _storeProduct(
        snapshot,
        InvoiceItem(
          description: row[2],
          quantity: Quantity.tryParse(row[3])!,
          unitPrice: Money.tryParse(row[4])!,
          productId: _optional(row[6]),
          sku: row[7],
          updateCatalogPrice: updatePrices[index],
        ),
        row[2],
        timestamp,
      );
      stored.add([...row.take(6), product[0], product[3]]);
    }
    if (draftId != null) _removeDraftById(snapshot, draftId);
    invoices.add(invoice);
    registered.addAll(stored);
    await _commit(
      snapshot.generation + 1,
      snapshot.rows,
      snapshot.deviceId,
      conflicts: snapshot.conflicts,
    );
    return stored;
  });

  List<String> _storeClient(
    _Snapshot snapshot,
    Client client,
    String timestamp,
  ) {
    final taxId = client.taxId;
    final clients = snapshot.rows['clients']!;
    final existing = clients
        .where(
          (row) => row[0] == client.id || (taxId != null && row[2] == taxId),
        )
        .firstOrNull;
    if (existing != null) return existing;

    final name = client.name.trim();
    if (taxId == null ||
        !RegExp(r'^[0-9]{11}$').hasMatch(taxId) ||
        name.isEmpty) {
      throw ArgumentError('El cliente debe provenir del padrón.');
    }
    final groupId = _requireGroup(snapshot, client.group);
    final row = _clientRow(client, taxId, taxId, groupId);
    _add(snapshot, 'clients', row, timestamp);
    return row;
  }

  @override
  Future<void> save(InvoiceDraft draft) => _update(
    (snapshot, timestamp) =>
        _writeDraft(snapshot, draft, _uuid.v4(), timestamp),
  );

  @override
  Future<void> replace(InvoiceDraft original, InvoiceDraft replacement) =>
      _update((snapshot, timestamp) {
        final row = _removeDraft(snapshot, original);
        _writeDraft(
          snapshot,
          replacement,
          row[0],
          row[6],
          changedAt: timestamp,
        );
      });

  @override
  Future<void> delete(InvoiceDraft draft) =>
      _update((snapshot, _) => _removeDraft(snapshot, draft));

  List<String> _removeDraft(_Snapshot snapshot, InvoiceDraft draft) {
    return _removeDraftById(snapshot, draft.localId) ??
        (throw StateError('Borrador no encontrado.'));
  }

  List<String>? _removeDraftById(_Snapshot snapshot, String? id) {
    final invoices = snapshot.rows['invoices']!;
    final index = invoices.indexWhere(
      (row) => row[0] == id && row[3] == 'draft',
    );
    if (index < 0) return null;
    final items = snapshot.rows['invoice_items']!;
    final itemIds = {
      for (final row in items)
        if (row[1] == id) row[0],
    };
    items.removeWhere((row) => row[1] == id);
    snapshot.rows['pending_changes']!.removeWhere(
      (row) =>
          (row[2] == 'invoices' && row[3] == id) ||
          (row[2] == 'invoice_items' && itemIds.contains(row[3])),
    );
    return invoices.removeAt(index);
  }

  void _writeDraft(
    _Snapshot snapshot,
    InvoiceDraft draft,
    String id,
    String createdAt, {
    String? changedAt,
  }) {
    final timestamp = changedAt ?? createdAt;
    final client =
        draft.localId == null &&
            draft.creditNoteFor == null &&
            draft.client.id != unidentifiedFinalConsumer.id
        ? _storeClient(snapshot, draft.client, timestamp)
        : [
            draft.client.id,
            draft.client.name,
            draft.client.taxId ?? '',
            draft.client.address ?? '',
          ];
    _add(snapshot, 'invoices', [
      id,
      client[0],
      client[1],
      'draft',
      'ARS',
      _decimal(draft.subtotal.cents, 2),
      createdAt,
      client[2],
      _optional(draft.client.address?.trim() ?? '') ?? client[3],
      draft.templateId ?? '',
      draft.templateVersion ?? '',
      '',
      draft.creditNoteFor?.pointOfSale.toString() ?? '',
      creditNoteTypes[draft.creditNoteFor?.documentType]?.toString() ?? '',
      draft.creditNoteFor?.number.toString() ?? '',
      '',
      '',
      '',
      '',
    ], timestamp);
    for (final (index, item) in draft.items.indexed) {
      final description = item.description.trim();
      if (description.isEmpty || description.length > 100) {
        throw ArgumentError('Concepto inválido.');
      }
      final product = draft.creditNoteFor == null
          ? _storeProduct(snapshot, item, description, timestamp)
          : null;
      _add(snapshot, 'invoice_items', [
        invoiceLineStorageKey(id, index),
        id,
        description,
        _decimal(item.quantity.thousandths, 3),
        _decimal(item.unitPrice.cents, 2),
        _decimal(item.subtotal.cents, 2),
        product?[0] ?? item.productId?.toString() ?? '',
        product?[3] ?? item.sku ?? '',
      ], timestamp);
    }
  }

  List<String> _storeProduct(
    _Snapshot snapshot,
    InvoiceItem item,
    String description,
    String timestamp,
  ) {
    final products = snapshot.rows['products']!;
    final sku = item.sku?.trim() ?? '';
    final skuMatch = sku.isEmpty
        ? null
        : products
              .where((row) => row[3].toUpperCase() == sku.toUpperCase())
              .firstOrNull;
    final productId = item.productId;
    final product = productId == null
        ? skuMatch
        : products.where((row) => row[0] == productId.toString()).firstOrNull;
    final price = _decimal(item.unitPrice.cents, 2);
    // A draft keeps its original line even if the catalog entry was deleted or edited.
    if (productId != null &&
        (product == null ||
            sku.isNotEmpty && product[3].toUpperCase() != sku.toUpperCase())) {
      return [productId.toString(), description, price, sku];
    }
    if (product != null) {
      if (item.updateCatalogPrice && product[2] != price) {
        final previous = [...product];
        product[2] = price;
        _queue(
          snapshot,
          'products',
          product,
          timestamp,
          'modificacion',
          previous: previous,
        );
      }
      return product;
    }
    final row = [_uuid.v7(), description, price, sku, ''];
    _add(snapshot, 'products', row, timestamp);
    return row;
  }

  void _add(
    _Snapshot snapshot,
    String table,
    List<String> row,
    String timestamp,
  ) {
    snapshot.rows[table]!.add(row);
    _queue(snapshot, table, row, timestamp, 'alta');
  }

  void _queue(
    _Snapshot snapshot,
    String table,
    List<String> row,
    String timestamp,
    String operation, {
    List<String>? previous,
    String? base,
  }) {
    snapshot.rows['pending_changes']!.add([
      _uuid.v4(),
      snapshot.deviceId,
      table,
      row[0],
      operation,
      base == ''
          ? '-'
          : base ?? (previous == null ? '' : catalogChecksum(table, previous)),
      jsonEncode(Map.fromIterables(_headers[table]!, row)),
      timestamp,
      'pending',
      '0',
      '',
    ]);
  }

  Future<void> _update(void Function(_Snapshot, String) change) =>
      _withLock(() async {
        final snapshot = await _readCurrent();
        change(snapshot, DateTime.now().toUtc().toIso8601String());
        await _commit(
          snapshot.generation + 1,
          snapshot.rows,
          snapshot.deviceId,
          conflicts: snapshot.conflicts,
        );
      });

  InvoiceDraft _readDraft(List<String> invoice, List<List<String>>? items) {
    if (items == null || items.isEmpty) {
      throw const FormatException('El borrador no tiene ítems.');
    }
    return InvoiceDraft.withItems(
      localId: invoice[0],
      creditNoteFor: creditSourceTypes.containsKey(int.tryParse(invoice[13]))
          ? (
              documentType: creditSourceTypes[int.parse(invoice[13])]!,
              pointOfSale: int.parse(invoice[12]),
              number: int.parse(invoice[14]),
            )
          : null,
      client: Client(
        id: RegExp(r'^[0-9]{11}$').hasMatch(invoice[7])
            ? invoice[7]
            : invoice[1],
        name: invoice[2],
        taxId: _optional(invoice[7]),
        address: _optional(invoice[8]),
      ),
      templateId: _optional(invoice[9]),
      templateVersion: _optional(invoice[10]),
      items: [
        for (final row in items)
          InvoiceItem(
            description: row[2],
            quantity:
                Quantity.tryParse(row[3]) ??
                (throw const FormatException('Cantidad de ítem inválida.')),
            unitPrice:
                Money.tryParse(row[4]) ??
                (throw const FormatException('Precio de ítem inválido.')),
            productId: _optional(row[6]),
            sku: _optional(row[7]),
          ),
      ],
    );
  }

  Future<_Snapshot> _readCurrent() async {
    final snapshots = await _snapshots();
    if (snapshots.isEmpty) {
      throw StateError('El almacenamiento todavía no fue inicializado.');
    }
    final active = snapshots.last;
    File file(String name) => File(p.join(active.path, name));
    final metadata = await _readMetadata(active);
    final version = metadata['schema_version'];
    if (version != workspaceSchemaVersion) {
      return _migrateSnapshot(active, metadata, version);
    }
    final rows = <String, List<List<String>>>{};
    for (final entry in _headers.entries) {
      if (catalogTables.contains(entry.key)) {
        final records =
            jsonDecode(await file('${entry.key}.json').readAsString()) as List;
        rows[entry.key] = [
          for (final record in records) readCatalogRecord(entry.key, record),
        ];
        continue;
      }
      final data = _codec.decode(await file('${entry.key}.csv').readAsString());
      if (data.isEmpty ||
          jsonEncode(data.first) != jsonEncode(entry.value) ||
          data.skip(1).any((row) => row.length != data.first.length)) {
        throw FormatException('CSV inválido: ${entry.key}.');
      }
      rows[entry.key] = [
        for (final row in data.skip(1)) row.cast<String>().toList(),
      ];
    }
    final generation = int.parse(p.basename(active.path).substring(9));
    return _Snapshot(
      generation,
      metadata['device_id'] as String,
      rows,
      _catalogConflicts(metadata),
    );
  }

  Future<_Snapshot> _migrateSnapshot(
    Directory active,
    Map<String, dynamic> metadata,
    Object? version,
  ) async {
    final generation = int.parse(p.basename(active.path).substring(9)) + 1;
    final deviceId = metadata['device_id'];
    try {
      if (deviceId is! String || deviceId.isEmpty) {
        throw const FormatException('Identificador local inválido.');
      }
      final migrated = await migrateWorkspace(
        active,
        version,
        _catalogConflicts(metadata),
        _codec,
      );
      await _commit(
        generation,
        migrated.rows,
        deviceId,
        conflicts: migrated.conflicts,
      );
      return _Snapshot(generation, deviceId, migrated.rows, migrated.conflicts);
    } on WorkspaceFailure {
      rethrow;
    } catch (_) {
      throw const WorkspaceFailure(
        'No se pudo migrar la copia local. Revisá su formato o el almacenamiento disponible. '
        'Se conservaron los datos originales.',
      );
    }
  }

  Future<List<Directory>> _snapshots() async {
    final directories = await root
        .list(followLinks: false)
        .where(
          (entry) =>
              entry is Directory &&
              _committedName.hasMatch(p.basename(entry.path)),
        )
        .cast<Directory>()
        .toList();
    return directories
      ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
  }

  Future<void> _commit(
    int generation,
    Map<String, List<List<String>>> rows,
    String deviceId, {
    bool retainPrevious = true,
    List<CatalogConflict> conflicts = const [],
  }) async {
    // The filesystem lock excludes other writers while these temporary files exist.
    await for (final entity in root.list(followLinks: false)) {
      if (entity is Directory &&
          p.basename(entity.path).startsWith('.staging_')) {
        await entity.delete(recursive: true);
      }
    }
    final staging = await root.createTemp('.staging_');
    try {
      for (final entry in _headers.entries) {
        if (catalogTables.contains(entry.key)) {
          await File(p.join(staging.path, '${entry.key}.json')).writeAsString(
            jsonEncode([
              for (final row in rows[entry.key]!) catalogRecord(entry.key, row),
            ]),
            flush: true,
          );
          continue;
        }
        await File(p.join(staging.path, '${entry.key}.csv')).writeAsString(
          _codec.encode([entry.value, ...rows[entry.key]!]),
          flush: true,
        );
      }
      await File(p.join(staging.path, 'metadata.json')).writeAsString(
        jsonEncode({
          'schema_version': workspaceSchemaVersion,
          'device_id': deviceId,
          if (conflicts.isNotEmpty)
            'catalog_conflicts': conflicts
                .map((conflict) => conflict.toJson())
                .toList(),
        }),
        flush: true,
      );
      await staging.rename(
        p.join(root.path, 'snapshot_${generation.toString().padLeft(12, '0')}'),
      );
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
    if (!retainPrevious) {
      for (final snapshot in (await _snapshots()).reversed.skip(1)) {
        await snapshot.delete(recursive: true);
      }
      return;
    }
    // Retain one prior consistent snapshot. Cleanup failure cannot undo a commit.
    try {
      final snapshots = await _snapshots();
      if (snapshots.length > 2) {
        for (final snapshot in snapshots.take(snapshots.length - 2)) {
          await snapshot.delete(recursive: true);
        }
      }
    } on FileSystemException {
      // Retry pruning during the next write.
    }
  }

  Future<T> _withLock<T>(Future<T> Function() action) {
    final key = p.normalize(root.absolute.path);
    final result = (_operations[key] ?? Future<void>.value()).then((_) async {
      await root.create(recursive: true);
      final lock = await File(p.join(root.path, '.lock'))
          .open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        try {
          return await action();
        } finally {
          await lock.unlock();
        }
      } finally {
        await lock.close();
      }
    });
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _operations[key] = tail;
    tail.then((_) {
      if (identical(_operations[key], tail)) _operations.remove(key);
    });
    return result;
  }
}

final class _Snapshot {
  const _Snapshot(this.generation, this.deviceId, this.rows, this.conflicts);
  final int generation;
  final String deviceId;
  final Map<String, List<List<String>>> rows;
  final List<CatalogConflict> conflicts;
}

String _decimal(BigInt units, int scale) {
  final digits = units.toString().padLeft(scale + 1, '0');
  final split = digits.length - scale;
  return '${digits.substring(0, split)}.${digits.substring(split)}';
}

String? _optional(String value) => value.isEmpty ? null : value;
