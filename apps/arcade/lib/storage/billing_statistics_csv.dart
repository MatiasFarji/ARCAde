import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:csv/csv.dart';
import 'package:path/path.dart' as p;

import '../billing_statistics.dart';

final _csv = Csv(autoDetect: false, dynamicTyping: false);

typedef BillingHistory = ({
  List<List<String>> invoices,
  List<List<String>> items,
});

class BillingStatisticsCsv {
  BillingStatisticsCsv(this.root);

  final Directory root;
  File get _customers =>
      File(p.join(root.path, 'billing_customer_statistics.csv'));
  File get _products =>
      File(p.join(root.path, 'billing_product_statistics.csv'));

  File get _concepts => File(p.join(root.path, 'billing_concepts.csv'));
  static final _conceptWrites = <String, Future<void>>{};

  Future<BillingStatistics> read() async {
    Future<String> readIfPresent(File file) async =>
        await file.exists() ? file.readAsString() : '';
    final files = await Future.wait([
      readIfPresent(_customers),
      readIfPresent(_products),
      readIfPresent(_concepts),
    ]);
    return Isolate.run(() => _decode(files));
  }

  Future<void> recordConcept(
    String invoice,
    String customer,
    int concept,
  ) async {
    if (customer.isEmpty || !const {1, 2, 3}.contains(concept)) return;
    final key = root.path;
    final previous = _conceptWrites[key];
    final write = () async {
      try {
        await previous;
      } on Exception {
        // A failed write does not prevent recording the next authorization.
      }
      await root.create(recursive: true);
      final file = _concepts;
      final empty = !await file.exists() || await file.length() == 0;
      await file.writeAsString(
        '${_csv.encode([
          if (empty) ['invoice_id', 'customer_id', 'concept'],
          [invoice, customer, concept],
        ])}\n',
        mode: FileMode.append,
      );
    }();
    _conceptWrites[key] = write;
    try {
      await write;
    } finally {
      if (identical(_conceptWrites[key], write)) _conceptWrites.remove(key);
    }
  }

  Future<void> write(BillingHistory history) async {
    final csv = await Isolate.run(() => _calculate(history));
    await root.create(recursive: true);
    final staging = await root.createTemp('.billing-statistics-');
    try {
      final customers = File(p.join(staging.path, 'customers'));
      final products = File(p.join(staging.path, 'products'));
      await Future.wait([
        customers.writeAsString(csv.$1, encoding: utf8),
        products.writeAsString(csv.$2, encoding: utf8),
      ]);
      await customers.rename(_customers.path);
      await products.rename(_products.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<void> clear() async {
    await _conceptWrites[root.path];
    for (final file in [_customers, _products, _concepts]) {
      if (await file.exists()) await file.delete();
    }
  }

  static BillingStatistics _decode(List<String> files) {
    final customers = <String, int>{
      for (final row in _csv.decode(files[0]).skip(1))
        row[0] as String: int.parse(row[1] as String),
    };
    final products = <String, Map<String, int>>{};
    for (final row in _csv.decode(files[1]).skip(1)) {
      (products[row[0] as String] ??= {})[row[1] as String] = int.parse(
        row[2] as String,
      );
    }
    final votes = <String, Map<int, int>>{};
    final recorded = <String>{};
    for (final row in _csv.decode(files[2]).skip(1)) {
      if (row.length != 3) continue;
      final concept = int.tryParse(row[2] as String);
      if (concept == null ||
          !const {1, 2, 3}.contains(concept) ||
          !recorded.add(row.first as String))
        continue;
      (votes[row[1] as String] ??= {}).update(
        concept,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    return BillingStatistics(
      customers: customers,
      products: products,
      concepts: {
        for (final vote in votes.entries)
          vote.key:
              ([...vote.value.keys]..sort((a, b) {
                    final frequency = vote.value[b]!.compareTo(vote.value[a]!);
                    return frequency == 0 ? a.compareTo(b) : frequency;
                  }))
                  .first,
      },
    );
  }

  static (String, String) _calculate(BillingHistory history) {
    final customers = <String, int>{};
    final products = <String, Map<String, int>>{};
    final invoiceCustomers = <String, String>{};
    final fiscalKeys = <String>{};
    for (final row in history.invoices) {
      if (row.length < 15 || row[3] != 'authorized' || row[13] != '11')
        continue;
      final customer = billingCustomerKey(row[1], row[7]);
      if (customer.isEmpty) continue;
      invoiceCustomers[row[0]] = customer;
      if (!fiscalKeys.add(row.getRange(11, 15).join('/'))) continue;
      customers.update(customer, (count) => count + 1, ifAbsent: () => 1);
    }

    final invoiceFiscalKeys = {
      for (final row in history.invoices)
        if (invoiceCustomers.containsKey(row[0]))
          row[0]: row.getRange(11, 15).join('/'),
    };
    final seen = <(String, String)>{};
    for (final line in history.items) {
      if (line.length < 6) continue;
      final customer = invoiceCustomers[line[1]];
      if (customer == null) continue;
      final product = billingProductKey(
        line.elementAtOrNull(6) ?? '',
        line.elementAtOrNull(7) ?? '',
        line[2],
      );
      if (!seen.add((invoiceFiscalKeys[line[1]]!, product))) continue;
      (products[customer] ??= {}).update(
        product,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    List<MapEntry<String, int>> ranked(Map<String, int> counts) =>
        counts.entries.toList()..sort((a, b) {
          final count = b.value.compareTo(a.value);
          return count == 0 ? a.key.compareTo(b.key) : count;
        });
    final rankedCustomers = ranked(customers);
    return (
      _csv.encode([
        ['customer_id', 'invoice_count'],
        for (final entry in rankedCustomers) [entry.key, entry.value],
      ]),
      _csv.encode([
        ['customer_id', 'product_key', 'invoice_count'],
        for (final customer in rankedCustomers)
          for (final entry in ranked(products[customer.key] ?? const {}))
            [customer.key, entry.key, entry.value],
      ]),
    );
  }
}
