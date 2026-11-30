import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';

import '../billing_period_fields.dart';
import '../client_search/name_search_provider.dart';
import '../invoice_index.dart';
import '../search_matching.dart';
import '../workspace.dart';
import 'demo_identity.dart';

const demoProfileCuit = '20987654326';

String _cuit(String firstTen) => '$firstTen${demoCuitDigit(firstTen)}';

final demoPracticeClients = [
  Client(
    id: 'demo-mercado-libre',
    name: 'Mercado Libre (demo)',
    taxId: _cuit('3090000000'),
  ),
  Client(id: 'demo-bbva', name: 'BBVA (demo)', taxId: _cuit('3090000001')),
];

final _examples = [
  (
    client: Client(
      id: 'demo-guide-jacaranda',
      name: 'Estudio Jacarandá',
      taxId: _cuit('2090000000'),
    ),
    description: 'Cuaderno de ejemplo',
    sku: 'DEMO-01',
    price: Money.tryParse('1500')!,
  ),
  (
    client: Client(
      id: 'demo-guide-ribera',
      name: 'Tienda La Ribera',
      taxId: _cuit('2090000001'),
    ),
    description: 'Asesoría de ejemplo',
    sku: 'DEMO-02',
    price: Money.tryParse('4500')!,
  ),
];

String demoCustomerName(String cuit) =>
    demoPracticeClients
        .where((client) => client.taxId == cuit)
        .firstOrNull
        ?.name ??
    demoName(cuit);

final class DemoClientNameProvider implements ClientNameProvider {
  const DemoClientNameProvider();

  @override
  String get name => 'ARCAde Demo';

  @override
  Future<ClientNamePage> search(String query, {String? cursor}) async => (
    matches: [
      for (final client in demoPracticeClients)
        if (matchesSearch(query, [client.name]))
          ClientNameMatch(name: client.name, taxId: client.taxId!),
    ],
    nextCursor: null,
  );
}

/// Called only with the isolated native demo workspace.
Future<InvoiceIndex> seedDemoExamples(Workspace workspace) async {
  final clients = await workspace.clients();
  final products = await workspace.products();
  final generalRegime = await workspace.invoicesRequireVat();
  final index = await workspace.syncInvoices();
  var issued = false;

  for (final example in _examples) {
    final client =
        clients.where((row) => row.taxId == example.client.taxId).firstOrNull ??
        example.client;
    if (!clients.any((row) => row.id == client.id))
      await workspace.addClient(client);
    var product = products.where((row) => row.sku == example.sku).firstOrNull;
    if (product == null) {
      await workspace.addProduct(
        example.description,
        example.price,
        example.sku,
      );
      product = (await workspace.products()).firstWhere(
        (row) => row.sku == example.sku,
      );
    }

    final page = await index.page(InvoiceFilter(taxId: client.taxId!));
    if (page.invoices.isNotEmpty) continue;
    final receiver = await workspace.invoiceReceiverDetails(client);
    final result = await workspace.issueInvoiceC(
      InvoiceDraft.withItems(
        client: client,
        items: [
          InvoiceItem(
            productId: product.id,
            description: product.description,
            quantity: Quantity.tryParse('1')!,
            unitPrice: product.unitPrice,
            sku: product.sku,
            updateCatalogPrice: false,
          ),
        ],
      ),
      (
        vatId: 5,
        vatRate: generalRegime ? InvoiceVatRate.standard : null,
        concept: 1,
        issuedOn: BillingPeriodSelection.format(billingIssueDate()),
        period: null,
        receiverAddress: receiver.address,
        saleTerms: invoiceSaleTermsOrDefault(receiver.saleTerms),
      ),
    );
    if (result.invoice == null) throw WorkspaceFailure(result.message);
    issued = true;
  }
  return issued ? workspace.syncInvoices() : index;
}
