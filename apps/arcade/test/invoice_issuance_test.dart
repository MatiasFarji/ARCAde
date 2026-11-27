import 'package:arca_client/arca_client.dart';
import 'package:arcade/invoice_issuance.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter_test/flutter_test.dart';

const _series = (issuer: '00000000000', pointOfSale: 1, documentType: 11);

InvoiceDraft _draft(String customer) => InvoiceDraft(
  client: Client(id: customer, name: customer),
  description: 'Servicio',
  quantity: Quantity.tryParse('1')!,
  unitPrice: Money.tryParse('12.50')!,
);

void main() {
  test(
    'retries an explicit number collision without reading the registry',
    () async {
      final fiscal = _Fiscal();
      final registry = _Registry();
      InvoiceIssuance device() => InvoiceIssuance(
        fiscal: fiscal,
        registry: registry,
        series: _series,
        retryDelay: Duration.zero,
      );
      final a = device();
      final b = device();
      expect(await Future.wait([a.issue(_draft('A')), b.issue(_draft('B'))]), [
        IssuanceOutcome.published,
        IssuanceOutcome.published,
      ]);
      expect(fiscal.numbers, [1, 1, 2]);
      expect(registry.readCount, 0);
      expect(registry.invoices.map((invoice) => invoice.id.number), [1, 2]);
      expect((await a.refresh()).map((invoice) => invoice.id.number), [2, 1]);
      expect(registry.readCount, 1);
    },
  );

  test('recovers the same fiscal number and reconciles an uncertain append on entry', () async {
    final fiscal = _Fiscal()..reportUncertain = true;
    final registry = _Registry()..loseAppendResponse = true;
    final billing = InvoiceIssuance(
      fiscal: fiscal,
      registry: registry,
      series: _series,
    );
    final draft = _draft('A');

    expect(await billing.issue(draft), IssuanceOutcome.uncertain);
    expect(registry.invoices, isEmpty);
    fiscal.allowRecovery = true;
    expect(await billing.issue(draft), IssuanceOutcome.pendingPublication);
    expect(fiscal.numbers, [1]);
    expect(registry.readCount, 0);
    expect((await billing.refresh()).single.cae, 'SIM-1');
    expect(registry.appendCount, 1);
    expect(await billing.issue(draft), IssuanceOutcome.published);
  });
}

final class _Fiscal implements FiscalAuthorizationService {
  final _delegate = SimulatedFiscalAuthorization();
  final numbers = <int>[];
  bool reportUncertain = false;
  bool allowRecovery = false;

  @override
  Future<int> lastAuthorized(FiscalSeries series) =>
      _delegate.lastAuthorized(series);

  @override
  Future<({AuthorizationResult result, IssuedInvoice? invoice})> authorize(
    FiscalRequestId id,
    InvoiceDraft draft,
  ) async {
    numbers.add(id.number);
    final response = await _delegate.authorize(id, draft);
    return reportUncertain
        ? (result: AuthorizationResult.uncertain, invoice: null)
        : response;
  }

  @override
  Future<IssuedInvoice?> recoverAuthorization(
    FiscalRequestId id,
    InvoiceDraft draft,
  ) async => allowRecovery ? _delegate.recoverAuthorization(id, draft) : null;
}

final class _Registry implements InvoiceRegistry {
  final invoices = <IssuedInvoice>[];
  int readCount = 0;
  int appendCount = 0;
  bool loseAppendResponse = false;

  @override
  Future<void> append(IssuedInvoice invoice) async {
    appendCount++;
    invoices.add(invoice);
    if (loseAppendResponse) throw Exception('Respuesta de append perdida');
  }

  @override
  Future<List<IssuedInvoice>> read() async {
    readCount++;
    return invoices.reversed.toList();
  }
}
