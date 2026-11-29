import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import '../invoice_export.dart';

Future<bool> saveInvoiceExport(
  InvoiceExportFormat format, {
  Iterable<String>? text,
  Stream<({String name, Uint8List bytes})>? pdfs,
}) async {
  if (text == null) throw UnsupportedError('PDF ZIP');
  final name = 'ARCAde-comprobantes.${format.extension}';
  final output = StringBuffer();
  if (format == InvoiceExportFormat.csv) output.write('\uFEFF');
  output.writeAll(text);
  await XFile.fromData(
    utf8.encode(output.toString()),
    name: name,
    mimeType: format.mime,
  ).saveTo(name);
  return true;
}
