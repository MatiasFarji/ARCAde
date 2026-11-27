import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';

import '../workspace.dart';
import 'csv_schema.dart';

final class IssuedInvoiceRow {
  IssuedInvoiceRow(this.values) : invoice = _parse(values);

  final List<String> values;
  final IssuedInvoice invoice;

  static final _columns = {
    for (final (index, name) in tableHeaders['invoices']!.indexed) name: index,
  };
  static final _issuer = RegExp(r'^[0-9]{11}$');
  static final _cae = RegExp(r'^[0-9]{14}$');

  static IssuedInvoice _parse(List<String> row) {
    String field(String name) => row.elementAtOrNull(_columns[name]!) ?? '';

    final issuer = field('cuit_emisor');
    final pointOfSale = int.tryParse(field('punto_venta')) ?? 0;
    final type = int.tryParse(field('tipo_comprobante')) ?? 0;
    final number = int.tryParse(field('numero_comprobante')) ?? 0;
    final cae = field('cae');
    final total = Money.tryParse(field('subtotal'));
    if (!_issuer.hasMatch(issuer) ||
        pointOfSale <= 0 ||
        type <= 0 ||
        number <= 0 ||
        total == null ||
        !_cae.hasMatch(cae)) {
      throw const WorkspaceFailure(
        'Hay una factura autorizada con datos fiscales incompletos.',
      );
    }
    return IssuedInvoice(
      id: FiscalRequestId(
        issuer: issuer,
        pointOfSale: pointOfSale,
        documentType: type,
        number: number,
      ),
      cae: cae,
      customer: field('client_name'),
      issuedAt: DateTime.tryParse(field('created_at')),
      receiverTaxId: field('cuit_cuil_cliente'),
      total: total,
    );
  }
}
