import 'dart:convert';
import 'dart:io';

import 'package:arca_client/arca_client.dart';
import 'package:csv/csv.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../invoice_index.dart';
import '../workspace.dart';
import 'csv_schema.dart';
import 'issued_invoice_row.dart';

final class CsvInvoiceIndex implements InvoiceIndex {
  CsvInvoiceIndex(Directory root, {this.offline = false})
    : _file = File(p.join(root.path, 'issued_invoices.csv'));

  final File _file;
  (InvoiceSort, bool)? _sort;
  Future<List<IssuedInvoice>>? _sorted;

  @override
  final bool offline;

  static final _codec = Csv(lineDelimiter: '\n', autoDetect: false);
  static final _headers = tableHeaders['invoices']!;
  static final _headerLine = _encodeRow(_headers);

  Future<bool> exists() => _file.exists();

  File get _revision => File('${_file.path}.revision');

  Future<bool> hasCurrentFormat() async {
    try {
      final file = await _file.open();
      try {
        final prefix = await file.read(_headerLine.length);
        return listEquals(prefix, _headerLine);
      } finally {
        await file.close();
      }
    } on FileSystemException {
      return false;
    }
  }

  Future<String?> revision() async {
    if (!await _revision.exists() || !await hasCurrentFormat()) return null;
    return _revision.readAsString();
  }

  Future<Map<String, dynamic>?> recordSnapshot() async {
    final raw = await revision();
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Map<String, ({String checksum, List<String> row})> privateItemRecords(
    Map<String, dynamic>? records,
  ) {
    final result = <String, ({String checksum, List<String> row})>{};
    for (final entry in (records ?? {}).entries) {
      final record = entry.value;
      if (record is! Map) continue;
      final checksum = record['checksum'];
      final row = record['row'];
      if (checksum is String &&
          row is List &&
          row.length == tableHeaders['invoice_items']!.length &&
          row.every((value) => value is String)) {
        result[entry.key] = (checksum: checksum, row: row.cast<String>());
      }
    }
    return result;
  }

  Future<({List<String> invoice, List<List<String>> items})?>
  issuedInvoiceDetails(IssuedInvoice invoice) async {
    final snapshot = await recordSnapshot();
    final records = snapshot?['invoices'];
    final itemRecords = snapshot?['items'];
    if (records is! Map<String, dynamic> ||
        itemRecords is! Map<String, dynamic>) {
      return null;
    }
    for (final record in records.values) {
      final fields = record is Map ? record['row'] : null;
      if (fields is! List ||
          fields.length != tableHeaders['invoices']!.length ||
          !fields.every((value) => value is String) ||
          fields[3] != 'authorized') {
        continue;
      }
      final row = fields.cast<String>();
      if (IssuedInvoiceRow(row).invoice.key != invoice.key) continue;
      final storedItems = privateItemRecords(itemRecords);
      final ids = record['itemIds'];
      if (ids is List) {
        if (ids.any((id) => storedItems[id]?.row[1] != row[0])) return null;
        return (
          invoice: row,
          items: [for (final id in ids) storedItems[id]!.row],
        );
      }
      final items = [
        for (final item in storedItems.values)
          if (item.row[1] == row[0]) item.row,
      ]..sort((left, right) => left[0].compareTo(right[0]));
      return (invoice: row, items: items);
    }
    return null;
  }

  Future<DateTime?> billingHistoryModified() async =>
      await exists() ? _file.lastModified() : null;

  Future<List<List<String>>> billingHistoryRows() async {
    if (!await exists()) return [];
    return _file
        .openRead()
        .transform(utf8.decoder)
        .transform(_codec.decoder)
        .skip(1)
        .map((row) => row.cast<String>())
        .toList();
  }

  Future<void> replace(List<IssuedInvoiceRow> rows, {String? revision}) async {
    _sorted = null;
    final sorted = rows.toList()
      ..sort(
        (left, right) => compareIssuedInvoices(left.invoice, right.invoice),
      );
    final staging = await _file.parent.createTemp('.issued-');
    try {
      final staged = File(p.join(staging.path, 'issued_invoices.csv'));
      final sink = staged.openWrite();
      try {
        sink.add(_headerLine);
        for (final (index, row) in sorted.indexed) {
          sink.add(_encodeRow(row.values));
          if (index % 256 == 255) await sink.flush();
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      await staged.rename(_file.path);
      if (revision != null) {
        final stamp = File(p.join(staging.path, 'revision'));
        await stamp.writeAsString(revision, flush: true);
        await stamp.rename(_revision.path);
      } else if (await _revision.exists()) {
        await _revision.delete();
      }
    } finally {
      await staging.delete(recursive: true);
    }
  }

  @override
  Future<InvoicePage> page(InvoiceFilter filter, {int cursor = 0}) async {
    if (filter.sort case final sort?) {
      final order = (sort, filter.ascending);
      if (_sort != order || _sorted == null) {
        _sort = order;
        _sorted = _readSorted(sort, filter.ascending);
      }
      final pending = _sorted!;
      try {
        return pageSortedInvoices(await pending, filter, cursor);
      } catch (_) {
        if (identical(pending, _sorted)) _sorted = null;
        rethrow;
      }
    }
    final matches = <IssuedInvoice>[];
    var offset = cursor;
    final rows = _file
        .openRead(cursor)
        .transform(utf8.decoder)
        .transform(_codec.decoder);
    await for (final data in rows) {
      final row = data.cast<String>();
      final start = offset;
      // The cache is written with this same codec, including its LF delimiter.
      offset += _encodeRow(row).length;
      if (start == 0) {
        _checkHeader(row);
        continue;
      }
      final invoice = IssuedInvoiceRow(row).invoice;
      if (!filter.matches(invoice)) continue;
      if (matches.length == invoicePageSize) return InvoicePage(matches, start);
      matches.add(invoice);
    }
    return InvoicePage(matches, null);
  }

  Future<List<IssuedInvoice>> _readSorted(
    InvoiceSort sort,
    bool ascending,
  ) async {
    final invoices = <IssuedInvoice>[];
    var header = true;
    await for (final row
        in _file.openRead().transform(utf8.decoder).transform(_codec.decoder)) {
      if (header) {
        _checkHeader(row);
        header = false;
      } else {
        invoices.add(IssuedInvoiceRow(row.cast<String>()).invoice);
      }
    }
    return invoices..sort((a, b) => compareInvoiceSort(a, b, sort, ascending));
  }

  static void _checkHeader(List<dynamic> row) {
    if (!listEquals(row, _headers)) {
      throw const WorkspaceFailure(
        'El índice local de facturas no es compatible.',
      );
    }
  }

  static List<int> _encodeRow(List<String> row) =>
      utf8.encode('${_codec.encode([row])}\n');
}
