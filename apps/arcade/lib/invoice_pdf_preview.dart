import 'dart:convert';

import 'invoice_pdf.dart';

Future<InvoicePdf> sampleInvoicePdf({InvoiceLogo? logo}) async {
  final date = DateTime(2026, 1, 1);
  return InvoicePdf(
    title: 'Factura B',
    letter: 'B',
    documentType: 6,
    pointOfSale: 1,
    number: 1,
    issueDate: date,
    issuer: (
      name: 'Emisor de ejemplo',
      taxId: '',
      address: 'Domicilio comercial de ejemplo',
      vatStatus: 'IVA Responsable Inscripto',
    ),
    receiver: (
      name: 'Receptor de ejemplo',
      taxId: '',
      address: '',
      vatStatus: 'Consumidor Final',
    ),
    lines: const [
      (
        description: 'Artículo de ejemplo',
        quantity: '1',
        unitPrice: '121,00',
        total: '121,00',
      ),
    ],
    amounts: const [(label: 'IVA contenido', value: '21,00')],
    total: 121,
    currency: 'ARS',
    exchangeRate: 1,
    authorizationCode: '',
    authorizationExpires: date,
    logoSvg: logo?.svg == true ? utf8.decode(logo!.bytes) : null,
    logoImage: logo?.svg == false ? logo!.bytes : null,
    preview: true,
  );
}
