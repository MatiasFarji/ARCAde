part of 'google_drive.dart';

typedef PrivateInvoiceRecord = ({
  String id,
  String name,
  String checksum,
  String key,
  String? modifiedAt,
});

String _catalogKey(String id) => sha256.convert(utf8.encode(id)).toString();

String _catalogName(String table, List<String> row) {
  final name = '${canonicalCatalogRow(table, row).first}.json';
  if (!isCatalogRecordFile(table, name)) {
    throw WorkspaceFailure('La identidad del registro en $table no es válida.');
  }
  return name;
}

extension GooglePrivateRecords on GoogleDrive {
  Future<({String folder, List<String> ids})> reserveInvoiceRecords(
    String root,
    int count,
  ) async {
    final folder = await _ensureInvoiceRecordFolder(root);
    final response = await _drive('GET', '/files/generateIds', {
      'count': '$count',
      'space': 'appDataFolder',
    });
    final ids = (response['ids'] as List?)?.whereType<String>().toList();
    if (ids == null || ids.length != count || ids.toSet().length != count) {
      throw const WorkspaceFailure(
        'Drive no reservó los IDs para el comprobante.',
      );
    }
    return (folder: folder, ids: ids);
  }

  Future<void> publishAuthorizedInvoice(
    String root, {
    required String folder,
    required List<String> ids,
    required IssuedInvoiceRow invoice,
    required List<List<String>> items,
  }) async {
    final generation = await _csvFolder(root);
    final current = await _certificateFolder(
      generation,
      'records_invoices',
      'invoices',
      'appDataFolder',
    );
    if (folder != current) {
      throw const WorkspaceFailure(
        'El respaldo activo de Drive cambió durante la emisión.',
      );
    }
    final name = '${invoice.values.first}.json';
    final content = encodeInvoiceRecord((
      invoice: invoice.values,
      items: items,
    ));
    final key = _recordKey(invoice);
    await _uploadText(
      {
        'id': ids.first,
        'name': name,
        'mimeType': 'application/json',
        'parents': [folder],
        'appProperties': {'arcade_role': 'record_invoices', 'record_key': key},
      },
      content,
      verifyConflict: true,
    );
    trace?.call('Drive: comprobante autorizado guardado en appDataFolder.');
  }

  Future<(String, List<PrivateInvoiceRecord>)> _recordsForTable(
    String root,
    String table,
  ) async {
    final directory = await _certificateFolder(
      root,
      'records_$table',
      table,
      'appDataFolder',
    );
    return (directory, await _recordEntries(directory, table));
  }

  Future<CatalogSyncResult> syncCatalog(
    String root,
    String table,
    List<List<String>> localRows,
    Map<String, CatalogChange> changes,
  ) async {
    assert(catalogTables.contains(table));
    final (folder, remote) = await _recordsForTable(
      await _csvFolder(root),
      table,
    );
    final records = <String, List<PrivateInvoiceRecord>>{};
    for (final record in remote) {
      (records[record.key] ??= []).add(record);
    }
    final local = {for (final row in localRows) _catalogKey(row.first): row};
    final changedKeys = changes.keys.map(_catalogKey).toSet();
    final rows = <List<String>>[];
    final accepted = <String, String>{};
    final conflicts = <CatalogConflict>[];

    Future<List<List<String>>> readVersions(
      List<PrivateInvoiceRecord> entries,
    ) async {
      final versions = <String, List<String>>{};
      for (final record in entries) {
        final cached = local[record.key];
        final row =
            cached != null && catalogChecksum(table, cached) == record.checksum
            ? cached
            : await _readRecord(record, table);
        versions[catalogChecksum(table, row)] = row;
      }
      return versions.values.toList();
    }

    void recordConflict(
      List<String> row,
      bool deleted,
      List<PrivateInvoiceRecord> entries,
      List<List<String>> versions,
    ) {
      conflicts.add(
        CatalogConflict(
          table: table,
          local: row,
          localDeleted: deleted,
          remote: versions,
          base: _catalogFingerprint(entries),
          modifiedAt: entries
              .map((entry) => entry.modifiedAt)
              .nonNulls
              .toSet()
              .toList(),
        ),
      );
    }

    for (final entry in records.entries) {
      if (changedKeys.contains(entry.key)) continue;
      final versions = await readVersions(entry.value);
      if (versions.length == 1) {
        rows.add(versions.single);
      } else {
        final cached = local[entry.key];
        if (cached != null) rows.add(cached);
        recordConflict(
          cached ?? versions.first,
          cached == null,
          entry.value,
          versions,
        );
      }
    }

    for (final entry in changes.entries) {
      final key = _catalogKey(entry.key);
      final change = entry.value;
      final row = change.row == null
          ? null
          : canonicalCatalogRow(table, change.row!);
      if (row != null && row.first != entry.key) {
        throw WorkspaceFailure(
          'La identidad del cambio en $table no coincide.',
        );
      }
      final desired = row == null ? '' : catalogChecksum(table, row);
      final existing =
          change.insert && row != null && !isCatalogCustomer(table, row)
          ? const <PrivateInvoiceRecord>[]
          : await _recordEntries(folder, table, recordKey: key);
      final current = _catalogFingerprint(existing);
      if (current != desired && current != change.base) {
        final versions = await readVersions(existing);
        // Legacy client JSON can have an extra time_zone field in its raw hash.
        final canonical = table == 'clients' && versions.length == 1
            ? catalogChecksum(table, versions.single)
            : null;
        if (canonical == null ||
            (canonical != desired && canonical != change.base)) {
          recordConflict(change.local, row == null, existing, versions);
          continue;
        }
      }
      if (current != desired) {
        if (row == null) {
          for (final record in existing) {
            try {
              await _response(
                'DELETE',
                Uri.https('www.googleapis.com', '/drive/v3/files/${record.id}'),
              );
            } on WorkspaceFailure catch (error) {
              if (error.httpStatus != 404) rethrow;
            }
          }
        } else {
          final content = encodeCatalogRecord(table, row);
          if (existing.isEmpty) {
            await _uploadText({
              'name': _catalogName(table, row),
              'mimeType': 'application/json',
              'parents': [folder],
              'appProperties': {
                'arcade_role': 'record_$table',
                'record_key': key,
              },
            }, content);
          } else {
            for (final record in existing) {
              if (record.checksum == desired) continue;
              await _uploadText(
                {'name': record.name, 'mimeType': 'application/json'},
                content,
                fileId: record.id,
              );
            }
          }
        }
      }
      accepted[entry.key] = desired;
      if (row != null) rows.add(row);
    }
    return (rows: rows, accepted: accepted, conflicts: conflicts);
  }

  String _catalogFingerprint(List<PrivateInvoiceRecord> records) =>
      (records.map((record) => record.checksum).toSet().toList()..sort()).join(
        ',',
      );

  Future<Uint8List> exportPrivateRecords(
    String root, {
    BackupCatalog? catalog,
    String? cuit,
    bool demo = false,
  }) async {
    final invoices = await listPrivateInvoiceRecords(root);
    final privateRoot = await _csvFolder(root);
    if (cuit != null && !isProfileCuit(cuit)) {
      throw ArgumentError.value(cuit, 'cuit');
    }
    final prefix = '${demo ? 'demo/' : ''}${cuit == null ? '' : '$cuit/'}';
    final archive = Archive();
    if (demo) archive.addFile(ArchiveFile.directory('demo/'));
    if (prefix.isNotEmpty) archive.addFile(ArchiveFile.directory(prefix));
    for (final table in [...catalogTables, 'invoices']) {
      archive.addFile(ArchiveFile.directory('$prefix$table/'));
      if (table == 'invoices') {
        final seen = <String, String>{};
        for (final invoice in invoices) {
          final record = await readInvoiceRecord(invoice);
          final encoded = encodeInvoiceRecord(record);
          final previous = seen[invoice.key];
          if (previous == encoded) continue;
          if (previous != null) {
            throw const WorkspaceFailure(
              'Hay versiones privadas distintas de un mismo comprobante.',
            );
          }
          seen[invoice.key] = encoded;
          archive.addFile(
            ArchiveFile.string('$prefix$table/${invoice.name}', encoded),
          );
        }
        continue;
      }
      final (_, records) = await _recordsForTable(privateRoot, table);
      final localRows = catalog?.rows[table] ?? const <List<String>>[];
      final covered = {
        for (final row in localRows)
          _catalogKey(canonicalCatalogRow(table, row).first),
        for (final id in catalog?.deleted[table] ?? const <String>{})
          _catalogKey(id),
      };
      final seen = <String, String>{};
      for (final record in records) {
        if (covered.contains(record.key)) continue;
        final row = await _readRecord(record, table);
        final key = _catalogKey(row.first);
        if (covered.contains(key)) continue;
        final encoded = encodeCatalogRecord(table, row);
        final previous = seen[key];
        if (previous == encoded) continue;
        if (previous != null) {
          throw WorkspaceFailure(
            'Hay registros privados en conflicto en $table.',
          );
        }
        seen[key] = encoded;
        archive.addFile(
          ArchiveFile.string(
            '$prefix$table/${_catalogName(table, row)}',
            encoded,
          ),
        );
      }
      for (final row in localRows) {
        archive.addFile(
          ArchiveFile.string(
            '$prefix$table/${_catalogName(table, row)}',
            encodeCatalogRecord(table, row),
          ),
        );
      }
    }
    return ZipEncoder().encodeBytes(archive);
  }

  Future<List<PrivateInvoiceRecord>> listPrivateInvoiceRecords(
    String root,
  ) async {
    final folder = await _ensureInvoiceRecordFolder(root);
    return _recordEntries(folder, 'invoices');
  }

  Future<String> _ensureInvoiceRecordFolder(String root) async {
    return _certificateFolder(
      await _csvFolder(root),
      'records_invoices',
      'invoices',
      'appDataFolder',
    );
  }

  Future<IssuedInvoiceRow> readPrivateInvoiceRecord(
    PrivateInvoiceRecord entry,
  ) async => IssuedInvoiceRow((await readInvoiceRecord(entry)).invoice);

  Future<InvoiceRecord> readInvoiceRecord(PrivateInvoiceRecord entry) async {
    final record = decodeInvoiceRecord(utf8.decode(await _recordBytes(entry)));
    if (_recordKey(IssuedInvoiceRow(record.invoice)) != entry.key) {
      throw const WorkspaceFailure(
        'La identidad de un comprobante privado no coincide.',
      );
    }
    return record;
  }

  Future<InvoiceRecord?> readPrivateInvoiceDetails(
    String root,
    String fiscalKey,
  ) async {
    final key = sha256
        .convert(utf8.encode(jsonEncode(fiscalKey.split('/'))))
        .toString();
    final records = await listPrivateInvoiceRecords(root);
    final entry = records.where((record) => record.key == key).firstOrNull;
    return entry == null ? null : readInvoiceRecord(entry);
  }

  Future<List<String>> _readRecord(
    PrivateInvoiceRecord entry,
    String table,
  ) async {
    final row = readCatalogRecord(
      table,
      jsonDecode(utf8.decode(await _recordBytes(entry))),
    );
    if (_catalogKey(row.first) != entry.key ||
        entry.name != '${row.first}.json') {
      throw WorkspaceFailure(
        'La identidad del registro en $table no coincide.',
      );
    }
    return row;
  }

  Future<Uint8List> _recordBytes(PrivateInvoiceRecord entry) async {
    final response = await _response(
      'GET',
      Uri.https('www.googleapis.com', '/drive/v3/files/${entry.id}', {
        'alt': 'media',
      }),
    );
    if (md5.convert(response.bodyBytes).toString() != entry.checksum) {
      throw const GoogleUnavailable();
    }
    return response.bodyBytes;
  }

  Future<List<PrivateInvoiceRecord>> _recordEntries(
    String folder,
    String table, {
    String? recordKey,
  }) async {
    String? page;
    final files = <PrivateInvoiceRecord>[];
    do {
      final data = await _drive('GET', '/files', {
        'q':
            "'$folder' in parents and trashed = false and "
            "appProperties has { key='arcade_role' and value='record_$table' }"
            "${recordKey == null ? '' : " and appProperties has { key='record_key' and value='$recordKey' }"}",
        'spaces': 'appDataFolder',
        'fields': 'nextPageToken,incompleteSearch,files(id,name,md5Checksum,appProperties,modifiedTime)',
        'pageSize': '100',
        'orderBy': 'createdTime desc',
        'pageToken': ?page,
      });
      if (data['incompleteSearch'] == true) throw const GoogleUnavailable();
      for (final raw in data['files'] as List? ?? const []) {
        final id = raw['id'];
        final name = raw['name'];
        final checksum = raw['md5Checksum'];
        final props = raw['appProperties'] as Map?;
        final key = props?['record_key'];
        final validName =
            name is String &&
            (table == 'invoices'
                ? invoiceRecordFile.hasMatch(name)
                : isCatalogRecordFile(table, name));
        if (id is! String ||
            name is! String ||
            !validName ||
            checksum is! String ||
            key is! String) {
          throw const WorkspaceFailure(
            'Drive devolvió metadatos incompletos de un registro.',
          );
        }
        if (recordKey != null && key != recordKey) continue;
        files.add((
          id: id,
          name: name,
          checksum: checksum,
          key: key,
          modifiedAt: raw['modifiedTime'] as String?,
        ));
      }
      page = data['nextPageToken'] as String?;
    } while (page != null);
    return files;
  }

  static String _recordKey(IssuedInvoiceRow row) => sha256
      .convert(utf8.encode(jsonEncode(row.values.sublist(11, 15))))
      .toString();
}
