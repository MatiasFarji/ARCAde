import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'redondea al centavo hacia arriba cuando el resto es exactamente medio',
    () {
      final price = Money.tryParse('0,01')!;

      expect(price.times(Quantity.tryParse('0,499')!).cents, BigInt.zero);
      expect(price.times(Quantity.tryParse('0,500')!).cents, BigInt.one);
      expect(price.times(Quantity.tryParse('0,501')!).cents, BigInt.one);
      expect(Money.tryParse('2,345'), isNull);
      expect(Money.tryParse('1e3'), isNull);
      expect(Quantity.tryParse('0'), isNull);
    },
  );

  test('recupera una solicitud incierta usando su identidad fiscal', () async {
    const id = FiscalRequestId(
      issuer: 'demo',
      pointOfSale: 1,
      documentType: 1,
      number: 1,
    );
    const otherPoint = FiscalRequestId(
      issuer: 'demo',
      pointOfSale: 2,
      documentType: 1,
      number: 1,
    );
    final draft = InvoiceDraft(
      client: const Client(id: 'sample', name: 'Cliente de ejemplo'),
      description: 'Servicio de ejemplo',
      quantity: Quantity.tryParse('1')!,
      unitPrice: Money.tryParse('1')!,
    );
    final service = DemoBillingService();
    expect(service.simulated, isTrue);
    var status = InvoiceStatus.draft.transitionTo(InvoiceStatus.sent);
    status = status.transitionTo(await service.submit(id, draft));
    expect(status, InvoiceStatus.uncertain);
    expect(() => status.transitionTo(InvoiceStatus.sent), throwsStateError);
    expect(await service.recover(otherPoint), InvoiceStatus.uncertain);
    expect(
      status.transitionTo(await service.recover(id)),
      InvoiceStatus.authorized,
    );
  });
}
