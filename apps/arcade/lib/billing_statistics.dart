import 'package:billing_domain/billing_domain.dart';

abstract interface class BillingStatisticsWorkspace {
  bool get useBillingStatistics;
  Future<void> saveUseBillingStatistics(bool value);
  Future<BillingStatistics> billingStatistics();
}

class BillingStatistics {
  const BillingStatistics({
    this.customers = const {},
    this.products = const {},
    this.concepts = const {},
    this.preferredConcept,
    this.monthOffsets = const {},
  });

  final Map<String, int> customers;
  final Map<String, Map<String, int>> products;
  final Map<String, int> concepts;
  final int? preferredConcept;
  final Map<int, int> monthOffsets;
}

String billingCustomerKey(String id, String? taxId) =>
    taxId == null || taxId.isEmpty ? id : taxId;

String billingProductKey(String id, String sku, String description) {
  if (id.isNotEmpty) return 'id:$id';
  if (sku.trim().isNotEmpty) return 'sku:${sku.trim().toUpperCase()}';
  return 'name:${description.trim().toLowerCase()}';
}

int billingProductCount(
  BillingStatistics statistics,
  Client client,
  Product product,
) {
  final counts =
      statistics.products[billingCustomerKey(client.id, client.taxId)];
  return counts?[billingProductKey('${product.id}', '', '')] ??
      counts?[billingProductKey('', product.sku ?? '', product.description)] ??
      counts?[billingProductKey('', '', product.description)] ??
      0;
}

List<Product> rankBillingProducts(
  BillingStatistics statistics,
  Client client,
  List<Product> products,
) => [...products]
  ..sort((a, b) {
    final rank = billingProductCount(
      statistics,
      client,
      b,
    ).compareTo(billingProductCount(statistics, client, a));
    return rank == 0
        ? a.description.toLowerCase().compareTo(b.description.toLowerCase())
        : rank;
  });
