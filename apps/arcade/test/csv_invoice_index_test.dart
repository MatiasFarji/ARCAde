import 'dart:convert';
import 'dart:io';

import 'package:arcade/invoice_index.dart';
import 'package:arcade/storage/csv_invoice_index.dart';
import 'package:arcade/storage/csv_schema.dart';
import 'package:arcade/storage/issued_invoice_row.dart';
import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('reads synced invoice details on first access offline', () async {
    final root = await Directory.systemTemp.createTemp('arcade-invoice-lines-');
    addTearDown(() => root.delete(recursive: true));
    final row = [..._row(1).values]..[0] = 'invoice-id';
    row[tableHeaders['invoices']!.indexOf('datos_pdf')] = jsonEncode({
      'IssuerName': 'Emisor',
    });
    final item = ['item-id', row[0], 'Servicio', '1', '23', '23', '', 'SKU'];
    final other = [...item]..[1] = 'another-invoice';
    final next = [...item]..[0] = 'another-item';
    await CsvInvoiceIndex(root).replace(
      [IssuedInvoiceRow(row)],
      revision: jsonEncode({
        'invoices': {
          'file-a': {
            'checksum': 'a',
            'row': row,
            'itemIds': [item.first, next.first],
          },
        },
        'items': {
          item.first: {'checksum': 'a', 'row': item},
          next.first: {'checksum': 'a', 'row': next},
          'file-c': {'checksum': 'c', 'row': other},
        },
      }),
    );

    final offline = CsvInvoiceIndex(root, offline: true);
    final invoice = (await offline.page(InvoiceFilter())).invoices.single;
    final details = await offline.issuedInvoiceDetails(invoice);
    expect(details?.invoice, row);
    expect(details?.items, [item, next]);
  });

  test('filters the recipient CUIT and paginates a global amount sort', () async {
    final root = await Directory.systemTemp.createTemp('arcade-invoices-sort-');
    addTearDown(() => root.delete(recursive: true));
    final index = CsvInvoiceIndex(root);
    final headers = tableHeaders['invoices']!;
    await index.replace([
      for (var number = 1; number <= 40; number++)
        IssuedInvoiceRow(
          [..._row(number).values]
            ..[headers.indexOf('subtotal')] = '$number.00'
            ..[headers.indexOf('created_at')] =
                '2026-11-${(number % 28 + 1).toString().padLeft(2, '0')}T12:00:00Z'
            ..[headers.indexOf('cuit_cuil_cliente')] = number == 2
                ? '20100000025'
                : '20100000017',
        ),
    ]);
    final filter = InvoiceFilter(
      taxId: '20-10000001-7',
      sort: InvoiceSort.amount,
      ascending: true,
    );
    final first = await index.page(filter);
    final second = await index.page(filter, cursor: first.nextCursor!);
    expect(first.invoices.first.id.number, 1);
    expect(first.invoices.last.id.number, 31);
    expect(second.invoices.first.id.number, 32);
    expect(second.invoices.last.id.number, 40);
    expect(second.invoices.last.issuedAt, isNotNull);
    expect(second.invoices.last.receiverTaxId, '20100000017');
  });

  test('invalidates an outdated cache revision so it can be rebuilt', () async {
    final root = await Directory.systemTemp.createTemp('arcade-invoices-');
    addTearDown(() => root.delete(recursive: true));
    final file = File(p.join(root.path, 'issued_invoices.csv'));
    final codec = Csv(lineDelimiter: '\n', autoDetect: false);
    final headers = tableHeaders['invoices']!;
    await file.writeAsString('${codec.encode([headers.take(7).toList()])}\n');

    await File('${file.path}.revision').writeAsString('revision');
    final index = CsvInvoiceIndex(root, offline: true);
    expect(await index.hasCurrentFormat(), isFalse);
    expect(await index.revision(), isNull);
    await index.replace([_row(1)], revision: 'revision');
    expect(await index.revision(), 'revision');
    expect((await index.page(InvoiceFilter())).invoices.single.id.number, 1);
  });

  test(
    'writes a sorted CSV and pages by byte offset across quoted Unicode rows',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-invoices-');
      addTearDown(() => root.delete(recursive: true));
      final index = CsvInvoiceIndex(root);
      await index.replace([
        for (var number = 1; number <= 65; number++) _row(number),
      ]);

      final csvFile = File(p.join(root.path, 'issued_invoices.csv'));
      expect(await csvFile.length(), greaterThan(64 * 1024));
      final csv = Csv(autoDetect: false).decode(await csvFile.readAsString());
      final headers = tableHeaders['invoices']!;
      final numberColumn = headers.indexOf('numero_comprobante');
      final templateColumn = headers.indexOf('template_id');
      expect(csv[1][numberColumn], '65');
      expect(csv[1][templateColumn], 'plantilla original');

      final first = await index.page(InvoiceFilter());
      expect(first.invoices.map((invoice) => invoice.id.number), [
        for (var i = 65; i >= 36; i--) i,
      ]);
      final second = await index.page(
        InvoiceFilter(),
        cursor: first.nextCursor!,
      );
      expect(second.invoices.map((invoice) => invoice.id.number), [
        for (var i = 35; i >= 6; i--) i,
      ]);
      final third = await index.page(
        InvoiceFilter(),
        cursor: second.nextCursor!,
      );
      expect(third.invoices.map((invoice) => invoice.id.number), [
        5,
        4,
        3,
        2,
        1,
      ]);
      expect(third.nextCursor, isNull);
    },
  );

  test(
    'filters the persisted snapshot when reopened without a spreadsheet',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-invoices-');
      addTearDown(() => root.delete(recursive: true));
      await CsvInvoiceIndex(root)
          .replace([_row(3, point: 2), _row(1), _row(2, type: 6)]);
      final offline = CsvInvoiceIndex(root, offline: true);
      expect(await offline.exists(), isTrue);
      final page = await offline.page(
        InvoiceFilter(query: 'área revisión', pointOfSale: 1, documentType: 11),
      );
      expect(page.invoices.single.id.number, 1);
      expect(page.nextCursor, isNull);
    },
  );
}

IssuedInvoiceRow _row(int number, {int point = 1, int type = 11}) {
  final values = {
    'status': 'authorized',
    'client_name': 'Área "Sur",\r\nRevisión',
    'direccion_cliente': 'Dirección, ' * 160,
    'subtotal': '23.00',
    'template_id': 'plantilla original',
    'cuit_emisor': '20100000017',
    'punto_venta': point.toString(),
    'tipo_comprobante': type.toString(),
    'numero_comprobante': number.toString(),
    'cae': number.toString().padLeft(14, '0'),
  };
  return IssuedInvoiceRow([
    for (final field in tableHeaders['invoices']!) values[field] ?? '',
  ]);
}
