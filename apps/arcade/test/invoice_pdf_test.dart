import 'dart:convert';

import 'package:arcade/invoice_pdf.dart';
import 'package:arcade/invoice_pdf_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'renders the sample with an empty logo unless one is supplied',
    () async {
      final sample = await sampleInvoicePdf();
      final bytes = await sample.render();
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      expect(sample.preview, isTrue);
      expect(sample.logoSvg, isNull);
      expect(sample.logoImage, isNull);
    },
  );

  test('names the file with the emitter and padded fiscal identifiers', () {
    expect(
      invoicePdfFilename(
        issuer: '30100000012',
        documentType: 1,
        pointOfSale: 4,
        number: 674,
      ),
      '30100000012_001_00004_00000674.pdf',
    );
  });

  test(
    'renders a credit note without branding and encodes the authorized data',
    () async {
      const party = (
        name: 'Ejemplo',
        taxId: '20100000017',
        address: 'Ejemplo',
        vatStatus: '',
      );
      final issue = DateTime(2026, 11, 21);
      final note = InvoicePdf(
        title: 'Nota de crédito B',
        letter: 'B',
        documentType: 8,
        pointOfSale: 1,
        number: 2,
        issueDate: issue,
        issuer: party,
        receiver: party,
        lines: const [
          (
            description: 'Ítem',
            quantity: '1',
            unitPrice: '12,30',
            total: '12,30',
          ),
        ],
        amounts: const [],
        total: 12.30,
        currency: 'ARS',
        exchangeRate: 1,
        authorizationCode: '12345678901234',
        authorizationExpires: issue,
        relatedDocument: 'Factura B 00001-00000001',
        receiverDocument: (type: 80, number: 20100000017),
      );
      final payload = jsonDecode(
        utf8.decode(base64.decode(note.verificationUri.queryParameters['p']!)),
      ) as Map;
      expect(payload['tipoCmp'], 8);
      expect(payload['nroCmp'], 2);
      expect(payload['importe'], 12.3);
      expect(payload['moneda'], 'PES');
      expect(payload['codAut'], 12345678901234);
      expect(ascii.decode((await note.render()).take(5).toList()), '%PDF-');
    },
  );
}
