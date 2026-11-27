import 'dart:convert';
import 'dart:typed_data';

import 'package:arca_client/arca_client.dart';
import 'package:http/http.dart' as http;

import '../email_templates.dart';
import '../invoice_pdf.dart';
import '../workspace.dart';

Future<void> sendGmailPdf(
  http.Client client,
  String accessToken,
  IssuedInvoice invoice, {
  required String sender,
  required String address,
  required String subject,
  required String body,
  required Uint8List pdf,
}) async {
  if (!validInvoiceEmail(address) || !validInvoiceEmail(sender)) {
    throw const WorkspaceFailure('El correo del cliente no es válido.');
  }
  final id = invoice.id;
  final filename = invoicePdfFilename(
    issuer: id.issuer,
    documentType: id.documentType,
    pointOfSale: id.pointOfSale,
    number: id.number,
  );
  const boundary = 'arcade-invoice-pdf';
  final mime = [
    'From: $sender',
    'To: $address',
    'Subject: =?UTF-8?B?${base64Encode(utf8.encode(subject))}?=',
    'MIME-Version: 1.0',
    'Content-Type: multipart/mixed; boundary="$boundary"',
    '',
    '--$boundary',
    'Content-Type: text/plain; charset=UTF-8',
    'Content-Transfer-Encoding: base64',
    '',
    ..._base64Lines(utf8.encode(body)),
    '--$boundary',
    'Content-Type: application/pdf; name="$filename"',
    'Content-Disposition: attachment; filename="$filename"',
    'Content-Transfer-Encoding: base64',
    '',
    ..._base64Lines(pdf),
    '--$boundary--',
    '',
  ].join('\r\n');
  final response = await client
      .post(
        Uri(
          scheme: 'https',
          host: 'gmail.googleapis.com',
          pathSegments: ['gmail', 'v1', 'users', sender, 'messages', 'send'],
        ),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'raw': base64UrlEncode(utf8.encode(mime))}),
      )
      .timeout(const Duration(seconds: 40));
  if (response.statusCode != 200) {
    throw WorkspaceFailure(
      'Gmail no confirmó el envío (HTTP ${response.statusCode}).',
    );
  }
}

Iterable<String> _base64Lines(List<int> bytes) sync* {
  final encoded = base64Encode(bytes);
  for (var offset = 0; offset < encoded.length; offset += 76) {
    yield encoded.substring(offset, (offset + 76).clamp(0, encoded.length));
  }
}
