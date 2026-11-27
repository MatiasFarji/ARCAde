import 'package:billing_domain/billing_domain.dart';

abstract interface class PadronService {
  bool get simulated;
  Future<List<Client>> findByDni(String dni);
  Future<List<Client>> findByTaxId(String taxId);
}

final class DemoPadronService implements PadronService {
  const DemoPadronService();

  @override
  bool get simulated => true;

  @override
  Future<List<Client>> findByTaxId(String taxId) async => [
    for (final record in [
      ...await findByDni('10000001'),
      ...await findByDni('10000002'),
    ])
      if (record.taxId == taxId) record,
  ];

  @override
  Future<List<Client>> findByDni(String dni) async => switch (dni) {
    '10000001' => const [
      Client(
        id: '20100000017',
        taxId: '20100000017',
        name: 'Alex Ejemplo',
        address: 'Calle de Prueba 100',
      ),
    ],
    '10000002' => const [
      Client(
        id: '20100000025',
        taxId: '20100000025',
        name: 'Cris Ejemplo',
        address: 'Calle de Prueba 200',
      ),
      Client(
        id: '23100000024',
        taxId: '23100000024',
        name: 'Dani Ejemplo',
        address: 'Calle de Prueba 300',
      ),
    ],
    _ => const [],
  };
}
