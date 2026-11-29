import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

typedef PdfParty = ({
  String name,
  String taxId,
  String address,
  String vatStatus,
});
typedef PdfLine = ({
  String description,
  String quantity,
  String unitPrice,
  String total,
});
typedef PdfAmount = ({String label, String value});

String invoicePdfFilename({
  required String issuer,
  required int documentType,
  required int pointOfSale,
  required int number,
}) =>
    '${issuer}_${documentType.toString().padLeft(3, '0')}_'
    '${pointOfSale.toString().padLeft(5, '0')}_'
    '${number.toString().padLeft(8, '0')}.pdf';

typedef InvoiceLogo = ({Uint8List bytes, bool svg});

void validateInvoiceLogo(InvoiceLogo logo) {
  if (logo.bytes.isEmpty || logo.bytes.length > 2 * 1024 * 1024) {
    throw const FormatException('El logo debe pesar hasta 2 MB.');
  }
  if (logo.svg) {
    pw.SvgImage(svg: utf8.decode(logo.bytes));
  } else {
    pw.MemoryImage(logo.bytes);
  }
}

/// The values must come from the immutable snapshot taken at authorization.
final class InvoicePdf {
  const InvoicePdf({
    required this.title,
    required this.letter,
    this.fiscalLegend,
    this.includedVat,
    required this.documentType,
    required this.pointOfSale,
    required this.number,
    required this.issueDate,
    required this.issuer,
    required this.receiver,
    required this.lines,
    required this.amounts,
    required this.total,
    required this.currency,
    required this.exchangeRate,
    required this.authorizationCode,
    required this.authorizationExpires,
    this.receiverDocument,
    this.relatedDocument,
    this.issuerDetails = const [],
    this.servicePeriod,
    this.logoSvg,
    this.logoImage,
    this.lineCodes = const [],
    this.issuerGrossIncome,
    this.issuerActivityStart,
    this.saleTerms,
    this.signatureSvg,
    this.preview = false,
    this.demo = false,
  });

  final String title;
  final String letter;
  final String? fiscalLegend;
  final num? includedVat;
  final int documentType;
  final int pointOfSale;
  final int number;
  final DateTime issueDate;
  final PdfParty issuer;
  final PdfParty receiver;
  final List<PdfLine> lines;
  final List<PdfAmount> amounts;
  final num total;
  final String currency;
  final num exchangeRate;
  final String authorizationCode;
  final DateTime authorizationExpires;
  final ({int type, int number})? receiverDocument;
  final String? relatedDocument;
  final List<String> issuerDetails;
  final ({DateTime? start, DateTime? end, DateTime? paymentDue})? servicePeriod;
  final String? logoSvg;
  final Uint8List? logoImage;
  final List<String> lineCodes;
  final String? issuerGrossIncome;
  final String? issuerActivityStart;
  final String? saleTerms;
  final String? signatureSvg;
  final bool preview;
  final bool demo;

  String get reference =>
      '${pointOfSale.toString().padLeft(5, '0')}-${number.toString().padLeft(8, '0')}';

  Uri get verificationUri {
    final payload = {
      'ver': 1,
      'fecha': issueDate.toIso8601String().substring(0, 10),
      'cuit': int.parse(issuer.taxId),
      'ptoVta': pointOfSale,
      'tipoCmp': documentType,
      'nroCmp': number,
      'importe': total,
      'moneda': currency == 'ARS' ? 'PES' : currency,
      'ctz': exchangeRate,
      if (receiverDocument case final document?) ...{
        'tipoDocRec': document.type,
        'nroDocRec': document.number,
      },
      'tipoCodAut': 'E',
      'codAut': int.parse(authorizationCode),
    };
    return Uri.https('www.arca.gob.ar', '/fe/qr/', {
      'p': base64.encode(utf8.encode(jsonEncode(payload))),
    });
  }

  Future<Uint8List> render() async {
    final regular = pw.Font.ttf(
      await rootBundle.load('config/pdf/LiberationSans-Regular.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('config/pdf/LiberationSans-Bold.ttf'),
    );
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(
        base: regular,
        bold: bold,
      ).copyWith(defaultTextStyle: const pw.TextStyle(fontSize: 8)),
      title: '$title $reference',
    );
    final copies = preview
        ? const ['VISTA PREVIA · SIN VALIDEZ FISCAL']
        : const ['ORIGINAL', 'DUPLICADO'];
    for (final copy in copies) {
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(14),
          header: (_) =>
              _pageHeader(demo ? '$copy · DEMO · SIN VALIDEZ FISCAL' : copy),
          footer: (context) => _pageFooter(context, copies.length),
          build: (_) => [
            _itemTable(),
            if (signatureSvg case final svg? when svg.trim().isNotEmpty)
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.SvgImage(svg: svg, width: 95, height: 29),
              ),
          ],
        ),
      );
    }
    return pdf.save();
  }

  String get _displayCurrency => currency == 'PES' ? 'ARS' : currency;

  pw.Widget _pageHeader(String copy) {
    final point = pointOfSale.toString().padLeft(4, '0');
    final voucher = number.toString().padLeft(8, '0');
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _frame(
          pw.SizedBox(
            height: 36,
            child: pw.Center(child: _bold(copy, size: 10)),
          ),
          padding: 0,
        ),
        pw.SizedBox(height: 2),
        _frame(
          pw.Column(
            children: [
              pw.SizedBox(
                height: 58,
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.only(left: 10, top: 4),
                        child: pw.Align(
                          alignment: pw.Alignment.topLeft,
                          child: switch ((logoSvg, logoImage)) {
                            (final svg?, _) when svg.trim().isNotEmpty =>
                              pw.SvgImage(svg: svg, width: 125, height: 38),
                            (_, final bytes?) => pw.Image(
                              pw.MemoryImage(bytes),
                              width: 125,
                              height: 38,
                              fit: pw.BoxFit.contain,
                            ),
                            _ => pw.SizedBox(width: 125, height: 38),
                          },
                        ),
                      ),
                    ),
                    _frame(
                      pw.SizedBox(
                        width: 37,
                        height: 27,
                        child: pw.Column(
                          children: [
                            pw.Text(
                              letter,
                              style: const pw.TextStyle(fontSize: 16),
                            ),
                            pw.Text(
                              'Cod. $documentType',
                              style: const pw.TextStyle(fontSize: 6),
                            ),
                          ],
                        ),
                      ),
                      padding: 1,
                    ),
                    pw.Expanded(
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 17, right: 4),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.end,
                          children: [
                            pw.Text(
                              title,
                              style: const pw.TextStyle(fontSize: 13),
                            ),
                            pw.Text(
                              'Punto de venta: $point   Comp. Nro: $voucher',
                            ),
                            pw.Text('Fecha de emisión: ${_date(issueDate)}'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: _labels([
                      'Razón social: ${issuer.name}',
                      'Domicilio comercial: ${issuer.address}',
                      'Condición frente al IVA: ${issuer.vatStatus}',
                      ...issuerDetails,
                    ]),
                  ),
                  pw.Expanded(
                    child: _labels([
                      'CUIT: ${issuer.taxId}',
                      'Ingresos Brutos: ${issuerGrossIncome ?? '—'}',
                      'Fecha de inicio de actividades: ${issuerActivityStart ?? '—'}',
                    ], right: true),
                  ),
                ],
              ),
            ],
          ),
          padding: 3,
        ),
        if (servicePeriod case final period?) ...[
          pw.SizedBox(height: 2),
          _frame(
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Período facturado desde: ${_pdfDate(period.start)}'),
                pw.Text('Hasta: ${_pdfDate(period.end)}'),
                pw.Text(
                  'Fecha de vto. para el pago: ${_pdfDate(period.paymentDue)}',
                ),
              ],
            ),
            padding: 4,
          ),
        ],
        pw.SizedBox(height: 2),
        if (_isUnidentifiedConsumerInvoice)
          _unidentifiedConsumerBox()
        else
          _frame(
            pw.Container(
              constraints: const pw.BoxConstraints(minHeight: 60),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: _labels([
                      if (receiver.taxId.isNotEmpty) 'CUIT: ${receiver.taxId}',
                      'Condición frente al IVA: ${receiver.vatStatus}',
                      'Condiciones de venta: ${saleTerms ?? '—'}',
                      if (relatedDocument case final related?)
                        'Comprobante asociado: $related',
                    ]),
                  ),
                  pw.Expanded(
                    child: _labels([
                      'Apellido y Nombre / Razón Social: ${receiver.name}',
                      'Domicilio: ${receiver.address}',
                    ], right: true),
                  ),
                ],
              ),
            ),
            padding: 4,
          ),
        pw.SizedBox(height: 2),
      ],
    );
  }

  bool get _isUnidentifiedConsumerInvoice =>
      const {6, 11}.contains(documentType) &&
      receiver.taxId.trim().isEmpty &&
      receiver.vatStatus.trim().toLowerCase() == 'consumidor final' &&
      (receiverDocument == null || receiverDocument == (type: 99, number: 0));

  pw.Widget _unidentifiedConsumerBox() {
    const size = 8.5;
    pw.Widget field(String label, String value, double labelWidth) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: labelWidth,
          child: _bold(label, size: size),
        ),
        pw.Expanded(
          child: pw.Text(value, style: const pw.TextStyle(fontSize: size)),
        ),
      ],
    );

    return _frame(
      pw.Container(
        constraints: const pw.BoxConstraints(minHeight: 54),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 33,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  field('Doc.:', '-', 24),
                  pw.SizedBox(height: 7),
                  field('Condición frente al IVA:', 'Consumidor Final', 110),
                  pw.SizedBox(height: 10),
                  field('Condición de venta:', saleTerms ?? '—', 92),
                ],
              ),
            ),
            pw.Expanded(
              flex: 27,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  _bold('Apellido y Nombre / Razón Social:', size: size),
                  pw.SizedBox(height: 7),
                  _bold('Domicilio:', size: size),
                ],
              ),
            ),
            pw.Spacer(flex: 40),
          ],
        ),
      ),
    );
  }

  static String _pdfDate(DateTime? date) => date == null
      ? '—'
      : '${date.day.toString().padLeft(2, '0')}/'
            '${date.month.toString().padLeft(2, '0')}/${date.year}';

  pw.Widget _itemTable() => pw.TableHelper.fromTextArray(
    headers: const [
      'Código',
      'Producto / Servicio',
      'Cantidad',
      'U. Medida',
      'Precio unit.',
      '% Bonif.',
      'Imp. Bonif.',
      'IVA',
      'Subtotal',
    ],
    data: [
      for (final (index, line) in lines.indexed)
        [
          lineCodes.elementAtOrNull(index) ?? '',
          line.description,
          line.quantity,
          '—',
          line.unitPrice,
          '0.00',
          '0.00',
          '—',
          line.total,
        ],
    ],
    border: null,
    headerDecoration: const pw.BoxDecoration(color: PdfColors.grey400),
    headerCellDecoration: const pw.BoxDecoration(
      border: pw.Border(
        right: pw.BorderSide(color: PdfColors.white, width: .7),
      ),
    ),
    headerStyle: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold),
    cellStyle: const pw.TextStyle(fontSize: 7.5),
    headerPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
    columnWidths: const {
      0: pw.FlexColumnWidth(1.0),
      1: pw.FlexColumnWidth(3.1),
      2: pw.FlexColumnWidth(1.0),
      3: pw.FlexColumnWidth(1.0),
      4: pw.FlexColumnWidth(1.15),
      5: pw.FlexColumnWidth(.8),
      6: pw.FlexColumnWidth(.9),
      7: pw.FlexColumnWidth(.55),
      8: pw.FlexColumnWidth(1.1),
    },
    cellAlignments: const {
      2: pw.Alignment.centerRight,
      4: pw.Alignment.centerRight,
      5: pw.Alignment.centerRight,
      6: pw.Alignment.centerRight,
      7: pw.Alignment.centerRight,
      8: pw.Alignment.centerRight,
    },
  );

  pw.Widget _pageFooter(pw.Context context, int copies) {
    final pages = (context.pagesCount / copies).ceil().clamp(
      1,
      context.pagesCount,
    );
    final page = (context.pageNumber - 1) % pages + 1;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _frame(
          pw.Container(
            constraints: const pw.BoxConstraints(minHeight: 51),
            alignment: pw.Alignment.centerRight,
            child: _labels(
              [
                for (final amount in amounts)
                  '${amount.label}: ${amount.value}',
                'Importe total: $_displayCurrency ${total.toStringAsFixed(2)}',
              ],
              right: true,
              size: 10,
            ),
          ),
          padding: 6,
        ),
        if (includedVat case final vat?) ...[
          pw.SizedBox(height: 4),
          _frame(
            _labels([
              'Régimen de Transparencia Fiscal al Consumidor (Ley 27.743)',
              'IVA Contenido: $_displayCurrency ${vat.toStringAsFixed(2)}',
              'Otros Impuestos Nacionales Indirectos: $_displayCurrency 0.00',
            ], size: 9),
            padding: 6,
          ),
        ],
        if (fiscalLegend case final legend?) ...[
          pw.SizedBox(height: 4),
          pw.Text(legend, style: const pw.TextStyle(fontSize: 8)),
        ],
        pw.SizedBox(height: 4),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (!preview)
                    pw.Text(
                      demo ? 'Autorización simulada' : 'Comprobante autorizado',
                    ),
                  pw.Text(
                    'Moneda: $_displayCurrency | Cotización: ${exchangeRate.toStringAsFixed(2)}',
                  ),
                  if (!preview && !demo) ...[
                    pw.SizedBox(height: 4),
                    pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: verificationUri.toString(),
                      width: 48,
                      height: 48,
                    ),
                  ],
                ],
              ),
            ),
            pw.Text('Pág. $page/$pages'),
            pw.Expanded(
              child: _labels([
                if (!preview) ...[
                  'CAE: $authorizationCode',
                  'Fecha Vto. CAE: ${_date(authorizationExpires)}',
                ],
              ], right: true),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _labels(
    List<String> rows, {
    bool right = false,
    double size = 8,
  }) => pw.Column(
    crossAxisAlignment: right
        ? pw.CrossAxisAlignment.end
        : pw.CrossAxisAlignment.start,
    children: [
      for (final row in rows)
        pw.Text(
          row,
          textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
          style: pw.TextStyle(fontSize: size),
        ),
    ],
  );

  static pw.Widget _frame(pw.Widget child, {double padding = 4}) =>
      pw.Container(
        padding: pw.EdgeInsets.all(padding),
        decoration: pw.BoxDecoration(border: pw.Border.all(width: .6)),
        child: child,
      );

  static String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

  static pw.Widget _bold(String value, {double size = 11}) => pw.Text(
    value,
    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: size),
  );
}
