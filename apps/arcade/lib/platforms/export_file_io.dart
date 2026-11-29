import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

import '../invoice_export.dart';
import 'android/documents.dart';

Future<bool> saveInvoiceExport(
  InvoiceExportFormat format, {
  Iterable<String>? text,
  Stream<({String name, Uint8List bytes})>? pdfs,
}) async {
  final name = 'ARCAde-comprobantes.${format.extension}';
  final destination = AndroidDocuments.isAvailable
      ? null
      : await getSaveLocation(
          suggestedName: name,
          acceptedTypeGroups: [
            XTypeGroup(
              label: format.label,
              extensions: [format.extension],
              mimeTypes: [format.mime],
              uniformTypeIdentifiers: [
                switch (format) {
                  InvoiceExportFormat.pdf => 'public.zip-archive',
                  InvoiceExportFormat.csv =>
                    'public.comma-separated-values-text',
                  InvoiceExportFormat.xml => 'public.xml',
                  InvoiceExportFormat.json => 'public.json',
                },
              ],
            ),
          ],
        );
  if (!AndroidDocuments.isAvailable && destination == null) return false;

  final root = await getTemporaryDirectory();
  final directory = await root.createTemp('arcade-export-');
  final file = File('${directory.path}/$name');
  try {
    if (format == InvoiceExportFormat.pdf) {
      await writeInvoicePdfZip(file.path, pdfs!);
    } else {
      final output = file.openWrite();
      try {
        await output.addStream(
          Stream.fromIterable(
            format == InvoiceExportFormat.csv
                ? const ['\uFEFF'].followedBy(text!)
                : text!,
          ).transform(utf8.encoder),
        );
      } finally {
        await output.close();
      }
    }
    if (AndroidDocuments.isAvailable) {
      return await AndroidDocuments.saveFile(name, format.mime, file.path);
    }
    await file.copy(destination!.path);
    return true;
  } finally {
    await directory.delete(recursive: true);
  }
}

Future<void> writeInvoicePdfZip(
  String path,
  Stream<({String name, Uint8List bytes})> pdfs,
) async {
  final output = OutputFileStream(path);
  try {
    final zip = ZipEncoder()..startEncode(output);
    await for (final pdf in pdfs) {
      zip.add(
        ArchiveFile.bytes(pdf.name, pdf.bytes)
          ..compression = CompressionType.none,
      );
    }
    zip.endEncode();
  } finally {
    await output.close();
  }
}
