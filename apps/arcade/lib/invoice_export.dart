import 'dart:convert';

import 'package:arca_client/arca_client.dart';

import 'email_templates.dart';

enum InvoiceExportFormat {
  pdf('PDF (ZIP)', 'zip', 'application/zip', null),
  csv('CSV / Excel', 'csv', 'text/csv', TemplateKind.exportCsv),
  xml('XML', 'xml', 'application/xml', TemplateKind.exportXml),
  json('JSON', 'json', 'application/json', TemplateKind.exportJson);

  const InvoiceExportFormat(this.label, this.extension, this.mime, this.kind);
  final String label;
  final String extension;
  final String mime;
  final TemplateKind? kind;

  static Iterable<InvoiceExportFormat> get textFormats =>
      values.where((format) => format.kind != null);
}

enum InvoiceExportDestination { file, clipboard }

const invoiceExportKeys = [
  'cuit_emisor',
  'punto_venta',
  'tipo_comprobante',
  'numero_comprobante',
  'fecha_emision',
  'cliente',
  'cuit_cuil_cliente',
  'cae',
  'total',
  'simulado',
];

final class InvoiceExportTemplate {
  const InvoiceExportTemplate({
    this.headers = true,
    this.names = const {},
    this.excludedKeys = const {},
  });

  final bool headers;
  final Map<String, String> names;
  final Set<String> excludedKeys;

  Iterable<String> get includedKeys =>
      invoiceExportKeys.where((key) => !excludedKeys.contains(key));

  Map<String, String> fields(IssuedInvoice invoice) {
    final values = _values(invoice);
    return {
      for (var index = 0; index < invoiceExportKeys.length; index++)
        if (!excludedKeys.contains(invoiceExportKeys[index]))
          name(invoiceExportKeys[index]): values[index],
    };
  }

  String name(String key) => names[key] ?? key;

  String encode() => jsonEncode({
    'headers': headers,
    'names': names,
    if (excludedKeys.isNotEmpty) 'excludedKeys': excludedKeys.toList(),
  });

  static InvoiceExportTemplate? decode(String body) {
    try {
      final value = jsonDecode(body);
      if (value case {
        'headers': final bool headers,
        'names': final Map names,
      }) {
        return InvoiceExportTemplate(
          headers: headers,
          excludedKeys: switch (value['excludedKeys']) {
            final List excluded =>
              invoiceExportKeys.where(excluded.contains).toSet(),
            _ => const {},
          },
          names: {
            for (final key in invoiceExportKeys)
              if (names[key] case final String name) key: name,
          },
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  bool validFor(InvoiceExportFormat format) {
    final aliases = includedKeys.map(name).toList();
    return aliases.isNotEmpty &&
        aliases.toSet().length == aliases.length &&
        aliases.every(
          (alias) =>
              alias.trim().isNotEmpty &&
              alias.length <= 80 &&
              !alias.contains(RegExp(r'[\x00-\x1f]')) &&
              (format != InvoiceExportFormat.xml ||
                  (RegExp(
                        r'^[\p{L}_][\p{L}\p{M}\p{N}_.-]*$',
                        unicode: true,
                      ).hasMatch(alias) &&
                      !alias.toLowerCase().startsWith('xml'))),
        );
  }
}

List<DocumentTemplate> invoiceExportTemplates(
  InvoiceExportFormat format,
  Iterable<DocumentTemplate> saved,
) {
  final kind = format.kind!;
  final defaultId = defaultTemplateId(kind)!;
  return [
    (
      id: defaultId,
      kind: kind,
      label: 'Default',
      subject: '',
      body: const InvoiceExportTemplate().encode(),
    ),
    ...saved.where((entry) {
      return entry.kind == kind &&
          entry.id != defaultId &&
          (InvoiceExportTemplate.decode(entry.body)?.validFor(format) ?? false);
    }),
  ];
}

DocumentTemplate activeInvoiceExportTemplate(
  InvoiceExportFormat format,
  Iterable<DocumentTemplate> saved,
) {
  final templates = invoiceExportTemplates(format, saved);
  final preferred = saved
      .where((entry) => entry.id == defaultTemplateId(format.kind!))
      .firstOrNull
      ?.subject;
  return templates.where((entry) => entry.id == preferred).firstOrNull ??
      templates.first;
}

String _decimal(BigInt cents) {
  final digits = cents.abs().toString().padLeft(3, '0');
  final split = digits.length - 2;
  return '${cents.isNegative ? '-' : ''}${digits.substring(0, split)}.${digits.substring(split)}';
}

List<String> _values(IssuedInvoice invoice) => [
  invoice.id.issuer,
  '${invoice.id.pointOfSale}',
  '${invoice.id.documentType}',
  '${invoice.id.number}',
  invoice.issuedAt?.toIso8601String() ?? '',
  invoice.customer,
  invoice.receiverTaxId ?? '',
  invoice.cae,
  _decimal(invoice.total.cents),
  invoice.simulated.toString(),
];

String _spreadsheetCell(String value, {required bool tabSeparated}) {
  // Neutralize spreadsheet formulas while preserving ordinary negative amounts.
  if (RegExp(r'^[\s\uFEFF]*[=+@-]').hasMatch(value) &&
      !RegExp(r'^-\d+(?:\.\d+)?$').hasMatch(value)) {
    value = "'$value";
  }
  if (tabSeparated && !value.contains(RegExp(r'["\t\r\n]'))) return value;
  return '"${value.replaceAll('"', '""')}"';
}

String _xmlValue(String value) =>
    const HtmlEscape(HtmlEscapeMode.element).convert(
      String.fromCharCodes(
        value.runes.where(
          (rune) =>
              rune == 9 ||
              rune == 10 ||
              rune == 13 ||
              rune >= 32 && rune != 0xfffe && rune != 0xffff,
        ),
      ),
    );

Iterable<String> invoiceExportText(
  InvoiceExportFormat format,
  InvoiceExportTemplate template,
  Iterable<IssuedInvoice> invoices, {
  InvoiceExportDestination destination = InvoiceExportDestination.file,
}) sync* {
  final keys = template.includedKeys.map(template.name).toList();
  switch (format) {
    case InvoiceExportFormat.pdf:
      throw ArgumentError.value(format);
    case InvoiceExportFormat.csv:
      final tabSeparated = destination == InvoiceExportDestination.clipboard;
      final delimiter = tabSeparated ? '\t' : ';';
      String row(Iterable<String> values) =>
          '${values.map((value) => _spreadsheetCell(value, tabSeparated: tabSeparated)).join(delimiter)}\r\n';
      if (template.headers) yield row(keys);
      for (final invoice in invoices) {
        yield row(template.fields(invoice).values);
      }
    case InvoiceExportFormat.xml:
      yield '<?xml version="1.0" encoding="UTF-8"?>\n<comprobantes>\n';
      for (final invoice in invoices) {
        final fields = template.fields(invoice);
        yield '  <comprobante>\n'
            '${[for (final field in fields.entries) '    <${field.key}>${_xmlValue(field.value)}</${field.key}>\n'].join()}'
            '  </comprobante>\n';
      }
      yield '</comprobantes>\n';
    case InvoiceExportFormat.json:
      yield '[\n';
      var first = true;
      for (final invoice in invoices) {
        if (!first) yield ',\n';
        yield jsonEncode(template.fields(invoice));
        first = false;
      }
      yield '\n]';
  }
}

// Android Binder has a shared 1 MiB transaction buffer. Bound both UTF-16
// payload and UTF-8 transport size, with room for IPC overhead.
const clipboardExportLimit = 256 * 1024;

Iterable<String> invoiceClipboardParts(
  Iterable<String> blocks, {
  int maxBytes = clipboardExportLimit,
}) sync* {
  var buffer = StringBuffer();
  var bytes = 0;
  for (final block in blocks) {
    final size = _clipboardBytes(block);
    if (bytes != 0 && bytes + size > maxBytes) {
      yield buffer.toString();
      buffer = StringBuffer();
      bytes = 0;
    }
    if (size <= maxBytes) {
      buffer.write(block);
      bytes += size;
      continue;
    }
    for (final rune in block.runes) {
      final charBytes = rune <= 0x7ff
          ? 2
          : rune <= 0xffff
          ? 3
          : 4;
      if (bytes + charBytes > maxBytes) {
        yield buffer.toString();
        buffer = StringBuffer();
        bytes = 0;
      }
      buffer.writeCharCode(rune);
      bytes += charBytes;
    }
  }
  if (bytes != 0) yield buffer.toString();
}

int _clipboardBytes(String text) => text.runes.fold(
  0,
  (sum, rune) =>
      sum +
      (rune <= 0x7ff
          ? 2
          : rune <= 0xffff
          ? 3
          : 4),
);
