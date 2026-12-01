import 'dart:io';

import 'package:arcade/storage/billing_statistics_csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('local CSV ranks customers and products by distinct invoices', () async {
    final root = await Directory.systemTemp.createTemp(
      'arcade-billing-history-',
    );
    addTearDown(() => root.delete(recursive: true));
    final store = BillingStatisticsCsv(root);

    List<String> invoice(
      String id,
      String customer,
      String type,
      String number,
    ) => [
      id,
      customer,
      'Customer',
      'authorized',
      'ARS',
      '30',
      '',
      '',
      '',
      '',
      '',
      '20100000017',
      '1',
      type,
      number,
    ];

    List<String> item(String id, String parent, String product) => [
      id,
      parent,
      'Item',
      '1',
      '10',
      '10',
      product,
      '',
    ];

    await store.write((
      invoices: [
        invoice('i1', 'C-1', '11', '1'),
        invoice('i2', 'C-2', '11', '2'),
        invoice('i3', 'C-2', '11', '3'),
        invoice('credit', 'C-1', '13', '1'),
        invoice('copy', 'C-2', '11', '3'),
      ],
      items: [
        item('l1', 'i1', '1'),
        item('l2', 'i2', '2'),
        item('l3', 'i3', '2'),
        item('l4', 'i3', '1'),
        item('l5', 'i3', '1'),
        item('l6', 'credit', '2'),
        item('l7', 'copy', '2'),
      ],
    ));
    final oldConcepts = File(p.join(root.path, 'billing_concepts.csv'));
    await oldConcepts.writeAsString(
      'invoice_id,customer_id,concept\n1,C-2,2\n',
    );
    await Future.wait([
      store.recordConcept('1', 'C-2', 2),
      store.recordConcept('2', 'C-2', 3, monthOffset: -1),
      store.recordConcept('3', 'C-2', 3),
    ]);
    await store.recordConcept('1', 'C-2', 2);
    final result = await store.read();
    expect(result.concepts, {'C-2': 3});
    expect(result.preferredConcept, 3);
    expect(result.monthOffsets, {3: -1});
    expect(
      await oldConcepts.readAsString(),
      startsWith('invoice_id,customer_id,concept,month_offset'),
    );
    expect(result.customers.keys, ['C-2', 'C-1']);
    expect(result.customers, {'C-2': 2, 'C-1': 1});
    expect(result.products['C-2']!.keys, ['id:2', 'id:1']);
    expect(result.products['C-1'], {'id:1': 1});
    expect(
      await File(p.join(root.path, 'billing_customer_statistics.csv'))
          .readAsString(),
      contains('customer_id,invoice_count'),
    );
    await store.clear();
    expect((await store.read()).customers, isEmpty);
  });
}
