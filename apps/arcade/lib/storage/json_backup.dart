import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../workspace.dart';
import 'csv_schema.dart';
import 'catalog_record.dart';
import 'issued_invoice_row.dart';
import 'invoice_record.dart';

const maxJsonBackupSize = 32 * 1024 * 1024;

Map<String, List<List<String>>> readJsonBackup(
  Uint8List bytes, {
  String? expectedCuit,
  bool demo = false,
}) {
  if (bytes.length > maxJsonBackupSize) {
    throw const WorkspaceFailure('El ZIP supera el límite de 32 MB.');
  }
  try {
    final directory = ZipDirectory()..read(InputMemoryStream(bytes));
    final names = directory.fileHeaders.map((file) => file.filename).toSet();
    if (names.contains('demo/') != demo) {
      throw const WorkspaceFailure(
        'El respaldo pertenece a otro modo de ARCAde.',
      );
    }
    final root = demo ? 'demo/' : '';
    final issuerFolder = RegExp('^$root([0-9]{11})/');
    final issuer = names
        .map((name) => issuerFolder.firstMatch(name)?[1])
        .nonNulls
        .firstOrNull;
    final prefix = issuer == null ? root : '$root$issuer/';
    if (expectedCuit != null && issuer != expectedCuit) {
      throw const WorkspaceFailure('El ZIP pertenece a otro CUIT/CUIL.');
    }
    if (prefix.isNotEmpty &&
        !names.every((name) => name == root || name.startsWith(prefix))) {
      throw const WorkspaceFailure('El ZIP debe contener un solo perfil.');
    }
    final found = {
      for (final name in names)
        if (name != prefix && name != root) name.substring(prefix.length),
    };
    final folders = {
      for (final name in [...catalogTables, 'invoices']) '$name/',
    };
    bool isInvoiceJson(String name) =>
        name.startsWith('invoices/') &&
        invoiceRecordFile.hasMatch(name.substring(9));
    String? catalogJsonTable(String name) {
      final segments = name.split('/');
      if (segments.length != 2 || !catalogTables.contains(segments.first)) {
        return null;
      }
      return isCatalogRecordFile(segments.first, segments.last)
          ? segments.first
          : null;
    }

    final size = directory.fileHeaders.fold<int>(
      0,
      (sum, entry) => sum + entry.uncompressedSize,
    );
    if (!found.containsAll(folders) ||
        found.any(
          (name) =>
              !folders.contains(name) &&
              !isInvoiceJson(name) &&
              catalogJsonTable(name) == null,
        ) ||
        directory.fileHeaders.length != names.length ||
        size > maxJsonBackupSize ||
        directory.fileHeaders.any(
          (entry) => entry.externalFileAttributes >> 28 == 0xa,
        )) {
      throw const WorkspaceFailure(
        'El ZIP debe contener un respaldo de ARCAde y pesar hasta 32 MB al extraerlo.',
      );
    }
    final tables = {
      for (final table in tableHeaders.keys) table: <List<String>>[],
    };
    final recordKeys = {
      for (final table in tableHeaders.keys) table: <String>{},
    };
    void addRow(String table, List<String> row) {
      if (table == 'invoices' && row[3] != 'authorized') {
        throw const WorkspaceFailure(
          'El respaldo contiene un comprobante sin autorización.',
        );
      }
      final key = table == 'invoices'
          ? IssuedInvoiceRow(row).invoice.key
          : row.first;
      if (key.isEmpty || !recordKeys[table]!.add(key)) {
        throw WorkspaceFailure(
          'Identidad de registro inválida o duplicada en $table.',
        );
      }
      tables[table]!.add(row);
    }

    for (final header in directory.fileHeaders) {
      if (demo && header.filename == root && header.uncompressedSize == 0) {
        continue;
      }
      final file = header.file;
      final filename = header.filename.substring(prefix.length);
      if ((prefix.isNotEmpty && filename.isEmpty) ||
          folders.contains(filename)) {
        if (header.uncompressedSize != 0) {
          throw const WorkspaceFailure('El ZIP contiene una carpeta inválida.');
        }
        continue;
      }
      if (file == null ||
          file.filename != header.filename ||
          (file.flags & 1) != 0 ||
          header.uncompressedSize < 0 ||
          (file.compressionMethod != CompressionType.none &&
              file.compressionMethod != CompressionType.deflate)) {
        throw WorkspaceFailure('El archivo $filename no es compatible.');
      }
      final output = _LimitedOutput(header.uncompressedSize);
      file.decompress(output);
      final content = output.getBytes();
      if (content.length != header.uncompressedSize ||
          getCrc32(content) != header.crc32) {
        throw WorkspaceFailure('El archivo $filename está dañado.');
      }
      if (isInvoiceJson(filename)) {
        final record = decodeInvoiceRecord(utf8.decode(content));
        addRow('invoices', record.invoice);
        for (final item in record.items) {
          addRow('invoice_items', item);
        }
        continue;
      }
      if (catalogJsonTable(filename) case final table?) {
        final row = readCatalogRecord(table, jsonDecode(utf8.decode(content)));
        if (filename != '$table/${row.first}.json') {
          throw WorkspaceFailure('La identidad no coincide en $filename.');
        }
        addRow(table, row);
        continue;
      }
      throw WorkspaceFailure('Archivo JSON no reconocido: $filename.');
    }
    return tables;
  } on WorkspaceFailure {
    rethrow;
  } catch (_) {
    throw const WorkspaceFailure('No se pudo leer el respaldo ZIP de ARCAde.');
  }
}

final class _LimitedOutput extends OutputMemoryStream {
  _LimitedOutput(this.limit);
  final int limit;

  void _check(int incoming) {
    if (incoming > limit - length) {
      throw const FormatException('Tamaño declarado del archivo incorrecto.');
    }
  }

  @override
  void writeByte(int value) {
    _check(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _check(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _check(stream.length);
    super.writeStream(stream);
  }
}
