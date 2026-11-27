import 'package:arca_client/arca_client.dart';

const invoicePageSize = 30;

enum InvoiceSort { number, date, amount, name, taxId }

String taxIdDigits(String value) => value.replaceAll(RegExp(r'[^0-9]'), '');

final class InvoiceFilter {
  InvoiceFilter({
    String query = '',
    String taxId = '',
    this.pointOfSale,
    this.documentType,
    this.sort,
    this.ascending = false,
  }) : taxId = taxIdDigits(taxId),
       _terms = query
           .trim()
           .toLowerCase()
           .split(RegExp(r'\s+'))
           .where((term) => term.isNotEmpty)
           .toList();

  final List<String> _terms;
  final String taxId;
  final InvoiceSort? sort;
  final bool ascending;
  final int? pointOfSale;
  final int? documentType;

  bool matches(IssuedInvoice invoice) {
    if ((pointOfSale != null && pointOfSale != invoice.id.pointOfSale) ||
        (documentType != null && documentType != invoice.id.documentType) ||
        (taxId.isNotEmpty &&
            !taxIdDigits(invoice.receiverTaxId ?? '').contains(taxId))) {
      return false;
    }
    if (_terms.isEmpty) return true;
    final text =
        '${invoice.formattedNumber} ${invoice.id.number} '
                '${invoice.customer} ${invoice.cae} ${invoice.receiverTaxId ?? ''}'
            .toLowerCase();
    final receiver = taxIdDigits(invoice.receiverTaxId ?? '');
    final number = taxIdDigits(invoice.formattedNumber);
    return _terms.every((term) {
      if (text.contains(term)) return true;
      if (!RegExp(r'^[0-9-]+$').hasMatch(term)) return false;
      final digits = taxIdDigits(term);
      return digits.isNotEmpty &&
          (receiver.contains(digits) || number.contains(digits));
    });
  }
}

final class InvoicePage {
  const InvoicePage(this.invoices, this.nextCursor);

  final List<IssuedInvoice> invoices;
  final int? nextCursor;
}

abstract interface class InvoiceIndex {
  bool get offline;
  Future<InvoicePage> page(InvoiceFilter filter, {int cursor = 0});
}

/// The demonstration has no native filesystem or remote storage.
final class DemoInvoiceIndex implements InvoiceIndex {
  DemoInvoiceIndex(this._invoices);

  final List<IssuedInvoice> _invoices;

  @override
  bool get offline => false;

  @override
  Future<InvoicePage> page(InvoiceFilter filter, {int cursor = 0}) async {
    final sort = filter.sort;
    if (sort == null) return pageSortedInvoices(_invoices, filter, cursor);
    final values = [..._invoices]
      ..sort((a, b) => compareInvoiceSort(a, b, sort, filter.ascending));
    return pageSortedInvoices(values, filter, cursor);
  }
}

InvoicePage pageSortedInvoices(
  List<IssuedInvoice> values,
  InvoiceFilter filter,
  int cursor,
) {
  final matches = <IssuedInvoice>[];
  for (var offset = cursor; offset < values.length; offset++) {
    final invoice = values[offset];
    if (!filter.matches(invoice)) continue;
    if (matches.length == invoicePageSize) {
      return InvoicePage(matches, offset);
    }
    matches.add(invoice);
  }
  return InvoicePage(matches, null);
}

int compareIssuedInvoices(IssuedInvoice left, IssuedInvoice right) {
  final number = right.id.number.compareTo(left.id.number);
  return number == 0 ? left.key.compareTo(right.key) : number;
}

int compareInvoiceSort(
  IssuedInvoice left,
  IssuedInvoice right,
  InvoiceSort sort,
  bool ascending,
) {
  final order = switch (sort) {
    InvoiceSort.number =>
      left.id.number.compareTo(right.id.number) * (ascending ? 1 : -1),
    InvoiceSort.date => _compareOptional(
      left.issuedAt,
      right.issuedAt,
      (a, b) => a.compareTo(b),
      ascending,
    ),
    InvoiceSort.amount =>
      left.total.cents.compareTo(right.total.cents) * (ascending ? 1 : -1),
    InvoiceSort.name =>
      left.customer.toLowerCase().compareTo(right.customer.toLowerCase()) *
          (ascending ? 1 : -1),
    InvoiceSort.taxId => _compareOptional(
      taxIdDigits(left.receiverTaxId ?? '').isEmpty
          ? null
          : taxIdDigits(left.receiverTaxId!),
      taxIdDigits(right.receiverTaxId ?? '').isEmpty
          ? null
          : taxIdDigits(right.receiverTaxId!),
      (a, b) => a.compareTo(b),
      ascending,
    ),
  };
  return order == 0 ? compareIssuedInvoices(left, right) : order;
}

int _compareOptional<T>(
  T? left,
  T? right,
  int Function(T, T) compare,
  bool ascending,
) {
  if (left == null) return right == null ? 0 : 1;
  if (right == null) return -1;
  return compare(left, right) * (ascending ? 1 : -1);
}
