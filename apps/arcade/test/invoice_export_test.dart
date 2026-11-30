import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:arcade/email_templates.dart';
import 'package:arcade/invoice_export.dart';
import 'package:arcade/invoice_export_dialog.dart';
import 'package:arcade/invoice_index.dart';
import 'package:arcade/invoice_search.dart';
import 'package:arcade/platforms/export_file_io.dart';
import 'package:arcade/workspace.dart';
import 'package:arca_client/arca_client.dart';
import 'package:archive/archive.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/gestures.dart';
import 'package:xml/xml.dart';

IssuedInvoice invoice(int number) => IssuedInvoice(
  id: FiscalRequestId(
    issuer: '20100000017',
    pointOfSale: 1,
    documentType: 11,
    number: number,
  ),
  cae: '00000000000001',
  customer: 'Compañía "&" 🐈',
  total: Money.fromCents(BigInt.from(-1234)),
);

void main() {
  test('exports renamed fields and optional CSV headers', () {
    const template = InvoiceExportTemplate(names: {'cliente': 'receptor'});
    final csv = invoiceExportText(InvoiceExportFormat.csv, template, [
      invoice(1),
    ]).toList();
    expect(csv.first, contains('"receptor"'));
    expect(csv.last, contains('"Compañía ""&"" 🐈"'));
    expect(csv.last, contains('"-12.34"'));
    expect(
      invoiceExportText(
        InvoiceExportFormat.csv,
        const InvoiceExportTemplate(headers: false),
        [invoice(1)],
      ),
      [csv.last],
    );

    final xml = XmlDocument.parse(
      invoiceExportText(InvoiceExportFormat.xml, template, [invoice(1)]).join(),
    );
    expect(
      xml.findAllElements('receptor').single.innerText,
      invoice(1).customer,
    );
    expect(
      const InvoiceExportTemplate(names: {'cliente': 'cae'})
          .validFor(InvoiceExportFormat.json),
      isFalse,
    );
    expect(
      const InvoiceExportTemplate(names: {'cliente': 'nombre completo'})
          .validFor(InvoiceExportFormat.xml),
      isFalse,
    );
  });

  test('copies CSV as tab-separated rows with the configured headers', () {
    const template = InvoiceExportTemplate(names: {'cliente': 'receptor'});
    final rows = invoiceExportText(InvoiceExportFormat.csv, template, [
      invoice(1),
      invoice(2),
    ], destination: InvoiceExportDestination.clipboard).toList();
    expect(rows.first.split('\t')[5], 'receptor');
    expect(rows[1].split('\t'), [
      '20100000017',
      '1',
      '11',
      '1',
      '',
      '"Compañía ""&"" 🐈"',
      '',
      '00000000000001',
      '-12.34',
      'false\r\n',
    ]);
    expect(rows[2].split('\t')[3], '2');

    final withoutHeaders = invoiceExportText(
      InvoiceExportFormat.csv,
      const InvoiceExportTemplate(headers: false),
      [invoice(1)],
      destination: InvoiceExportDestination.clipboard,
    );
    expect(withoutHeaders, [rows[1]]);
  });

  test('omits deselected fields in each format and in clipboard CSV', () {
    const template = InvoiceExportTemplate(
      excludedKeys: {'cae', 'cliente'},
      names: {'cliente': 'total'},
    );
    final saved = InvoiceExportTemplate.decode(template.encode())!;
    expect(saved.excludedKeys, template.excludedKeys);
    for (final format in InvoiceExportFormat.textFormats) {
      expect(saved.validFor(format), isTrue);
      for (final destination in InvoiceExportDestination.values) {
        final text = invoiceExportText(format, saved, [
          invoice(1),
        ], destination: destination).join();
        expect(text, isNot(contains('00000000000001')));
        expect(text, isNot(contains('Compañía')));
        expect(text, contains('-12.34'));
      }
    }
    final legacy = InvoiceExportTemplate.decode('{"headers":true,"names":{}}')!;
    expect(legacy.includedKeys, invoiceExportKeys);
    expect(
      InvoiceExportTemplate(excludedKeys: invoiceExportKeys.toSet())
          .validFor(InvoiceExportFormat.json),
      isFalse,
    );
  });

  test('chooses the saved default independently by format', () {
    const format = InvoiceExportFormat.json;
    final builtIn = activeInvoiceExportTemplate(format, []);
    final personal = (
      id: 'personal',
      kind: format.kind!,
      label: 'Personal',
      subject: '',
      body: const InvoiceExportTemplate(names: {'cliente': 'receptor'})
          .encode(),
    );
    final preference = (
      id: defaultTemplateId(format.kind!)!,
      kind: format.kind!,
      label: builtIn.label,
      subject: personal.id,
      body: builtIn.body,
    );
    final saved = [preference, personal];
    expect(activeInvoiceExportTemplate(format, saved), personal);
    expect(
      activeInvoiceExportTemplate(InvoiceExportFormat.csv, saved).label,
      'Default',
    );
    expect(activeInvoiceExportTemplate(format, [preference]), builtIn);
  });

  test(
    'clipboard parts reassemble Unicode documents with intact delimiters',
    () {
      final invoices = [for (var i = 1; i <= 10; i++) invoice(i)];
      for (final format in InvoiceExportFormat.textFormats) {
        final text = invoiceExportText(
          format,
          const InvoiceExportTemplate(),
          invoices,
        );
        final parts = invoiceClipboardParts(text, maxBytes: 96).toList();
        expect(parts.length, greaterThan(1));
        expect(parts.join(), text.join());
        for (final part in parts) {
          expect(part.length * 2, lessThanOrEqualTo(96));
          expect(utf8.encode(part).length, lessThanOrEqualTo(96));
          expect(part, isNot(contains('\uFFFD')));
        }
        if (format == InvoiceExportFormat.json) {
          expect(parts.first, startsWith('['));
          expect(parts.last, endsWith(']'));
          final rows = jsonDecode(parts.join()) as List;
          expect(rows.first['cae'], '00000000000001');
        }
      }
    },
  );

  test('writes readable ZIP entries from sequential PDFs', () async {
    final directory = await Directory.systemTemp.createTemp(
      'arcade-export-test-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/test.zip';
    Stream<({String name, Uint8List bytes})> pdfs() async* {
      for (var i = 0; i < 20; i++) {
        yield (
          name: '$i.pdf',
          bytes: Uint8List.fromList(utf8.encode('%PDF $i')),
        );
      }
    }

    await writeInvoicePdfZip(path, pdfs());
    final archive = ZipDecoder().decodeBytes(
      await File(path).readAsBytes(),
      verify: true,
    );
    expect(archive.files.length, 20);
    expect(utf8.decode(archive.files.last.content), '%PDF 19');
  });

  testWidgets('previews the newest invoice before saving an export template', (
    tester,
  ) async {
    final workspace = _Templates();
    IssuedInvoice dated(int number, DateTime date) {
      final source = invoice(number);
      return IssuedInvoice(
        id: source.id,
        cae: source.cae,
        customer: 'Cliente $number',
        total: source.total,
        issuedAt: date,
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InvoiceExportCatalog(
            workspace: workspace,
            cachedTemplates: null,
            invoices: Future.value(
              DemoInvoiceIndex([
                dated(99, DateTime(2025)),
                dated(1, DateTime(2026)),
              ]),
            ),
            onChanged: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Predeterminada'), findsNWidgets(3));
    await tester.tap(find.text('Nueva plantilla').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Mi CSV');
    final caeCheckbox = find.byKey(const ValueKey('export-field-cae'));
    await tester.ensureVisible(caeCheckbox);
    await tester.tap(caeCheckbox);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vista previa'));
    await tester.pumpAndSettle();
    expect(workspace.saved, isEmpty);
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('Cliente 1'), findsOneWidget);
    expect(find.text('Cliente 99'), findsNothing);
    expect(find.text('00000000000001'), findsNothing);
    final scroll = find.byKey(const ValueKey('csv-preview-scroll'));
    final controller = tester.widget<SingleChildScrollView>(scroll).controller!;
    expect(controller.position.maxScrollExtent, greaterThan(0));
    expect(find.byType(Scrollbar), findsWidgets);
    await tester.drag(
      find.descendant(of: scroll, matching: find.text('cuit_emisor')),
      const Offset(-160, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(workspace.saved.single.label, 'Mi CSV');
    expect(
      InvoiceExportTemplate.decode(workspace.saved.single.body)!.excludedKeys,
      {'cae'},
    );
    final setDefault = find.widgetWithIcon(IconButton, Icons.star_outline);
    await tester.ensureVisible(setDefault);
    await tester.tap(setDefault);
    await tester.pumpAndSettle();
    expect(
      activeInvoiceExportTemplate(
        InvoiceExportFormat.csv,
        workspace.saved,
      ).label,
      'Mi CSV',
    );
  });

  testWidgets('the download menu exports selected invoices', (tester) async {
    final issued = invoice(1);
    final selection = <InvoiceSelection?>[];
    final selectionTarget = GlobalKey();
    final confirmationTarget = GlobalKey();
    InvoiceExportFormat? selectedFormat;
    InvoiceExportDestination? selectedDestination;
    List<IssuedInvoice>? selectedInvoices;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InvoiceSearch(
              invoices: Future.value(DemoInvoiceIndex([issued])),
              onRefresh: null,
              selectionKey: selectionTarget,
              confirmationKey: confirmationTarget,
              onSelectionChanged: selection.add,
              canExportPdf: true,
              onExport: (format, destination, invoices) async {
                selectedDestination = destination;
                selectedFormat = format;
                selectedInvoices = invoices;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.download_outlined));
    await tester.pumpAndSettle();
    for (final format in InvoiceExportFormat.values) {
      expect(find.text(format.label), findsOneWidget);
    }
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
    expect(find.text('Exportar como archivo'), findsOneWidget);
    await tester.tap(find.text('Copiar al portapapeles'));
    await tester.pumpAndSettle();
    expect(find.byKey(selectionTarget), findsOneWidget);
    expect(selection, [(exporting: true, ready: false)]);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(selection.last, (exporting: true, ready: true));
    await tester.tap(find.byKey(confirmationTarget));
    await tester.pumpAndSettle();
    expect(selectedFormat, InvoiceExportFormat.json);
    expect(selectedDestination, InvoiceExportDestination.clipboard);
    expect(selectedInvoices, [issued]);
    expect(selection.last, isNull);
  });
}

class _Templates implements TemplateWorkspace {
  final saved = <DocumentTemplate>[];

  @override
  Future<List<DocumentTemplate>> templates() async => saved.toList();

  @override
  Future<void> saveTemplate(DocumentTemplate template) async {
    saved.add(
      template.id.isEmpty
          ? (
              id: 'personal',
              kind: template.kind,
              label: template.label,
              subject: template.subject,
              body: template.body,
            )
          : template,
    );
  }

  @override
  Future<void> deleteTemplate(String id) async =>
      saved.removeWhere((template) => template.id == id);
}
