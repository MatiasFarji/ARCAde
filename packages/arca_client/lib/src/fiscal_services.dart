import 'dart:async';

import 'package:billing_domain/billing_domain.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'padron.dart';
import 'soap_client.dart';
import 'soap_contract.dart';
import 'wsaa.dart';

final class ArcaServiceException implements Exception {
  const ArcaServiceException(this.method, this.codes);
  final String method;
  final List<int> codes;

  @override
  String toString() => 'ARCA rechazó $method. Códigos: ${codes.join(', ')}.';
}

typedef ReceiverVatOption = ({int id, String label});
typedef ReceiverVatSelection = ({
  List<ReceiverVatOption> options,
  ReceiverVatOption? detected,
  ReceiverVatOption? suggested,
  String? manualSelectionReason,
  InvoiceVatRate? originalRate,
});

// RG 1415, Anexo II, apartado A, título II, inciso d (RG 5824).
final _consumerIdentificationThreshold = BigInt.from(1000000000);

bool consumerFinalRequiresIdentification(Money total) =>
    total.cents >= _consumerIdentificationThreshold;

String regularInvoiceClass(int receiverVatId) =>
    const {1, 6, 13, 16}.contains(receiverVatId) ? 'A' : 'B';

String invoiceClassForDocument(int documentType) => switch (documentType) {
  1 || 3 => 'A',
  6 || 8 => 'B',
  _ => 'C',
};

enum InvoiceVatRate {
  zero(3, 0, '0%'),
  reduced(4, 1050, '10,5%'),
  standard(5, 2100, '21%'),
  increased(6, 2700, '27%'),
  five(8, 500, '5%'),
  twoAndHalf(9, 250, '2,5%');

  const InvoiceVatRate(this.id, this.basisPoints, this.label);
  final int id;
  final int basisPoints;
  final String label;

  ({BigInt net, BigInt tax}) split(BigInt cents, {required bool inclusive}) {
    final base = BigInt.from(10000);
    final rate = BigInt.from(basisPoints);
    final divisor = inclusive ? base + rate : base;
    final tax = (cents * rate + divisor ~/ BigInt.two) ~/ divisor;
    return (net: inclusive ? cents - tax : cents, tax: tax);
  }

  ({BigInt net, BigInt tax, Money total}) amounts(
    InvoiceDraft draft, {
    required bool inclusive,
  }) {
    var net = BigInt.zero;
    var tax = BigInt.zero;
    for (final item in draft.items) {
      final line = split(item.subtotal.cents, inclusive: inclusive);
      net += line.net;
      tax += line.tax;
    }
    return (net: net, tax: tax, total: Money.fromCents(net + tax));
  }
}

final class _MissingReceiverName implements Exception {}

typedef InvoiceCServicePeriod = ({String start, String end, String paymentDue});

typedef InvoiceCAuthorization = ({String cae, String expiresOn});

final class WsfeClient {
  WsfeClient(this.wsaa, this.cuit) {
    _validateCuit(cuit);
  }

  final WsaaClient wsaa;
  final String cuit;
  final _creditNotesByPoint =
      <
        (int, int),
        List<({BigInt cents, List<CreditNoteReference> invoices})>
      >{};

  /// Covers additional WSFEv1 operations, including parameters, CAE and CAEA.
  Future<XmlElement> call(
    String operation, [
    Map<String, Object?> parameters = const {},
  ]) => _callBilling(wsaa, ArcaService.wsfe, cuit, operation, parameters);

  Future<ReceiverVatSelection> receiverVatSelection({
    required String invoiceClass,
    required String? receiverTaxId,
    int? originalVatId,
    InvoiceVatRate? originalRate,
  }) async {
    final hasDocument = receiverTaxId?.trim().isNotEmpty == true;
    final options = [
      for (final invoiceOption
          in invoiceClass == 'AB' ? ['A', 'B'] : [invoiceClass])
        for (final option in await receiverVatOptions(invoiceOption))
          if ((invoiceClass != 'AB' ||
                  regularInvoiceClass(option.id) == invoiceOption) &&
              (hasDocument || option.id == 5))
            option,
    ];
    if (options.isEmpty) {
      throw ArcaProtocolException(
        'ARCA no devolvió condiciones de IVA para comprobantes clase $invoiceClass.',
      );
    }
    if (originalVatId != null) {
      final option = options
          .where((option) => option.id == originalVatId)
          .firstOrNull;
      if (option == null) {
        throw const ArcaProtocolException(
          'WSFE no admite la condición de IVA de la factura original para la nota de crédito.',
        );
      }
      return (
        options: options,
        detected: option,
        suggested: null,
        manualSelectionReason: null,
        originalRate: originalRate,
      );
    }
    String reason;
    ReceiverVatOption? suggested;
    if (receiverTaxId == null || receiverTaxId.trim().isEmpty) {
      suggested = options.singleWhere((option) => option.id == 5);
      reason = 'El receptor no tiene un CUIT para consultar en ARCA.';
    } else {
      try {
        final detectedId = await ArcaPadronClient(
          wsaa,
          cuit,
        )._unambiguousReceiverVatId(receiverTaxId);
        for (final option in options) {
          if (option.id == detectedId) {
            return (
              options: options,
              detected: option,
              suggested: null,
              manualSelectionReason: null,
              originalRate: originalRate,
            );
          }
        }
        reason = detectedId == null
            ? 'La Constancia de Inscripción no permite determinar la condición de IVA.'
            : 'ARCA no admite la condición detectada para los comprobantes de este emisor.';
      } on _MissingReceiverName {
        suggested = options.where((option) => option.id == 5).firstOrNull;
        reason =
            'ARCA indicó que falta el nombre o apellido en la constancia del receptor.'
            '${suggested == null ? '' : ' Se preseleccionó Consumidor Final. Revisá la condición antes de emitir.'}';
      } on ArcaProtocolException catch (error) {
        reason = error.message.contains('coe.notAuthorized')
            ? 'El certificado ARCAde no está autorizado para Constancia de Inscripción (coe.notAuthorized). Elegí la condición de IVA del receptor.'
            : 'No se pudo consultar la Constancia de Inscripción. ${error.message}';
      } on TimeoutException {
        reason =
            'ARCA tardó demasiado en responder la consulta de inscripción.';
      } on http.ClientException {
        reason = 'Falló la conexión con ARCA al consultar la inscripción.';
      } on FormatException {
        reason = 'ARCA devolvió una constancia con formato inesperado.';
      } on ArgumentError {
        reason = 'El CUIT del receptor no es válido para consultar en ARCA.';
      }
    }
    wsaa.soap.trace?.call('IVA del receptor: $reason');
    return (
      options: options,
      detected: null,
      suggested: suggested,
      manualSelectionReason: reason,
      originalRate: originalRate,
    );
  }

  Future<List<ReceiverVatOption>> receiverVatOptions(
    String invoiceClass,
  ) async {
    const operation = 'FEParamGetCondicionIvaReceptor';
    final response = (await call(operation, {
      'ClaseCmp': invoiceClass,
    })).requireChild('${operation}Result');
    _throwServiceErrors(operation, response);
    return [
      for (final row in response.requireChild('ResultGet').childElements)
        if (row.name.local == 'CondicionIvaReceptor' &&
            row.fieldText('Cmp_Clase') == invoiceClass)
          if (int.tryParse(row.fieldText('Id') ?? '') case final id?
              when id > 0)
            if (row.fieldText('Desc') case final label? when label.isNotEmpty)
              (id: id, label: label),
    ];
  }

  Future<int?>? _issuerVatLookup;

  Future<int?> issuerVatId() async {
    final lookup = _issuerVatLookup ??= ArcaPadronClient(
      wsaa,
      cuit,
    )._unambiguousReceiverVatId(cuit);
    try {
      final result = await lookup;
      if (result == null) _issuerVatLookup = null;
      return result;
    } on _MissingReceiverName {
      _issuerVatLookup = null;
      return null;
    } catch (_) {
      _issuerVatLookup = null;
      rethrow;
    }
  }

  Future<List<int>> caePointsOfSale({
    bool monotributeOnly = false,
    bool generalOnly = false,
  }) async {
    const operation = 'FEParamGetPtosVenta';
    final response = (await call(operation)).requireChild('${operation}Result');
    _throwServiceErrors(operation, response);
    final points = <int>{};
    final rows =
        response
            .child('ResultGet')
            ?.childElements
            .where((element) => element.name.local == 'PtoVenta') ??
        const <XmlElement>[];
    var otherModes = 0;
    var blockedOrUnknown = 0;
    var closed = 0;
    var invalidNumbers = 0;
    final modes = <String, int>{};
    final safeMode = RegExp(r'^[a-zA-Z0-9 _-]{1,8}$');
    for (final point in rows) {
      final mode = point.fieldText('EmisionTipo')?.toUpperCase();
      final supportsCae =
          (!generalOnly && mode == 'CAE - MONOTRIBUTO') ||
          (!monotributeOnly && mode == 'CAE');
      final modeLabel = switch (mode) {
        null => 'ausente',
        '' => 'vacío',
        final value when supportsCae || safeMode.hasMatch(value) => value,
        _ => 'formato inesperado',
      };
      modes.update(modeLabel, (count) => count + 1, ifAbsent: () => 1);
      if (!supportsCae) {
        otherModes++;
        continue;
      }
      if (point.fieldText('Bloqueado')?.toUpperCase() != 'N') {
        blockedOrUnknown++;
        continue;
      }
      final closedOn = point.fieldText('FchBaja')?.toUpperCase() ?? '';
      if (closedOn.isNotEmpty && closedOn != 'NULL') {
        closed++;
        continue;
      }
      final number = int.tryParse(point.fieldText('Nro') ?? '');
      if (number == null || number < 1 || number > 99999) {
        invalidNumbers++;
        continue;
      }
      points.add(number);
    }
    wsaa.soap.trace?.call(
      'WSFE: puntos informados: ${rows.length}; descartados por modalidad '
      'distinta de CAE o ausente: $otherModes, bloqueo o estado ausente: '
      '$blockedOrUnknown, fecha de baja: $closed, número inválido: $invalidNumbers.',
    );
    if (modes.isNotEmpty) {
      final summary = modes.entries.map((mode) => '${mode.key}=${mode.value}');
      wsaa.soap.trace?.call(
        'WSFE: EmisionTipo recibido: ${summary.join(', ')}.',
      );
    }
    return points.toList()..sort();
  }

  Future<int> lastAuthorized({
    required int pointOfSale,
    required int documentType,
  }) async {
    const operation = 'FECompUltimoAutorizado';
    final response = (await call(operation, {
      'PtoVta': pointOfSale,
      'CbteTipo': documentType,
    })).requireChild('${operation}Result');
    _throwServiceErrors(operation, response);
    final number = int.tryParse(response.fieldText('CbteNro') ?? '');
    if (number == null ||
        number < 0 ||
        int.tryParse(response.fieldText('PtoVta') ?? '') != pointOfSale ||
        int.tryParse(response.fieldText('CbteTipo') ?? '') != documentType) {
      throw const ArcaProtocolException(
        'WSFEv1 devolvió una numeración inesperada.',
      );
    }
    return number;
  }

  Future<InvoiceCAuthorization> requestInvoiceC({
    required int pointOfSale,
    required int number,
    required Client receiver,
    required int receiverVatId,
    required Money total,
    required String issuedOn,
    required int concept,
    InvoiceCServicePeriod? servicePeriod,
    CreditNoteReference? creditNoteFor,
    int? invoiceType,
    InvoiceVatRate? vatRate,
    BigInt? net,
    BigInt? vat,
  }) async {
    final expectedCredit = creditNoteTypes[creditNoteFor?.documentType];
    final documentType = invoiceType ?? expectedCredit ?? 11;
    final receiverCuit = receiver.taxId?.trim() ?? '';
    final anonymous =
        receiverCuit.isEmpty &&
        const {6, 8, 11, 13}.contains(documentType) &&
        receiverVatId == 5;
    final taxId = anonymous ? '0' : receiverCuit;
    final receiverDocument = anonymous ? 99 : 80;
    if (!anonymous) _validateCuit(taxId);
    if (anonymous && consumerFinalRequiresIdentification(total)) {
      throw ArgumentError(
        'El importe requiere identificar al consumidor final.',
      );
    }
    final hasVat = const {1, 3, 6, 8}.contains(documentType);
    if (creditNoteFor == null
        ? !creditNoteTypes.containsKey(documentType)
        : documentType != expectedCredit) {
      throw ArgumentError(
        'La nota de crédito debe corresponder a la clase de la factura asociada.',
      );
    }
    if (hasVat &&
        (vatRate == null ||
            net == null ||
            vat == null ||
            net <= BigInt.zero ||
            vat < BigInt.zero ||
            net + vat != total.cents ||
            invoiceClassForDocument(documentType) !=
                regularInvoiceClass(receiverVatId))) {
      throw ArgumentError('Clase o importes del comprobante inválidos.');
    }
    final fiscalDate = RegExp(r'^[0-9]{8}$');
    if (number < 1 ||
        pointOfSale < 1 ||
        pointOfSale > 99999 ||
        receiverVatId < 1 ||
        total.cents <= BigInt.zero ||
        (creditNoteFor != null &&
            (creditNoteFor.pointOfSale < 1 ||
                creditNoteFor.pointOfSale > 99999 ||
                creditNoteFor.number < 1)) ||
        !fiscalDate.hasMatch(issuedOn) ||
        !const {1, 2, 3}.contains(concept) ||
        (concept == 1) != (servicePeriod == null) ||
        (servicePeriod != null &&
            (!fiscalDate.hasMatch(servicePeriod.start) ||
                !fiscalDate.hasMatch(servicePeriod.end) ||
                !fiscalDate.hasMatch(servicePeriod.paymentDue) ||
                servicePeriod.start.compareTo(servicePeriod.end) > 0 ||
                servicePeriod.paymentDue.compareTo(issuedOn) < 0))) {
      throw ArgumentError('Datos del comprobante inválidos.');
    }
    String decimal(BigInt value) {
      final cents = value.toString().padLeft(3, '0');
      return '${cents.substring(0, cents.length - 2)}.${cents.substring(cents.length - 2)}';
    }

    final amount = decimal(total.cents);
    const operation = 'FECAESolicitar';
    final response = (await call(operation, {
      'FeCAEReq': {
        'FeCabReq': {
          'CantReg': 1,
          'PtoVta': pointOfSale,
          'CbteTipo': documentType,
        },
        'FeDetReq': {
          'FECAEDetRequest': [
            {
              'Concepto': concept,
              'DocTipo': receiverDocument,
              'DocNro': taxId,
              'CbteDesde': number,
              'CbteHasta': number,
              'CbteFch': issuedOn,
              'ImpTotal': amount,
              'ImpTotConc': '0.00',
              'ImpNeto': hasVat ? decimal(net!) : amount,
              'ImpOpEx': '0.00',
              'ImpTrib': '0.00',
              'ImpIVA': hasVat ? decimal(vat!) : '0.00',
              if (hasVat)
                'Iva': {
                  'AlicIva': [
                    {
                      'Id': vatRate!.id,
                      'BaseImp': decimal(net!),
                      'Importe': decimal(vat!),
                    },
                  ],
                },
              'MonId': 'PES',
              'MonCotiz': '1',
              'CondicionIVAReceptorId': receiverVatId,
              if (creditNoteFor != null)
                'CbtesAsoc': {
                  'CbteAsoc': [
                    {
                      'Tipo': creditNoteFor.documentType,
                      'PtoVta': creditNoteFor.pointOfSale,
                      'Nro': creditNoteFor.number,
                      'Cuit': cuit,
                    },
                  ],
                },
              if (servicePeriod != null) ...{
                'FchServDesde': servicePeriod.start,
                'FchServHasta': servicePeriod.end,
                'FchVtoPago': servicePeriod.paymentDue,
              },
            },
          ],
        },
      },
    })).requireChild('${operation}Result');
    _throwServiceErrors(operation, response);
    final header = response.requireChild('FeCabResp');
    final details = response.requireChild('FeDetResp').childElements.toList();
    if (details.length != 1 ||
        details.single.name.local != 'FECAEDetResponse' ||
        header.fieldText('Cuit') != cuit ||
        int.tryParse(header.fieldText('PtoVta') ?? '') != pointOfSale ||
        header.fieldText('CbteTipo') != '$documentType' ||
        header.fieldText('CantReg') != '1') {
      throw const ArcaProtocolException(
        'ARCA devolvió una autorización que no coincide con la solicitud.',
      );
    }
    final detail = details.single;
    if (int.tryParse(detail.fieldText('CbteDesde') ?? '') != number ||
        int.tryParse(detail.fieldText('CbteHasta') ?? '') != number ||
        detail.fieldText('DocTipo') != '$receiverDocument' ||
        detail.fieldText('DocNro') != taxId ||
        detail.fieldText('Concepto') != '$concept') {
      throw const ArcaProtocolException(
        'ARCA devolvió un detalle que no coincide con la factura.',
      );
    }
    if (header.fieldText('Resultado') == 'R' &&
        detail.fieldText('Resultado') == 'R') {
      final observations =
          detail.child('Observaciones')?.childElements ?? const <XmlElement>[];
      throw ArcaServiceException(operation, [
        for (final observation in observations)
          if (int.tryParse(observation.fieldText('Code') ?? '')
              case final code?)
            code,
      ]);
    }
    final cae = detail.fieldText('CAE') ?? '';
    final expiresOn = detail.fieldText('CAEFchVto') ?? '';
    if (header.fieldText('Resultado') != 'A' ||
        detail.fieldText('Resultado') != 'A' ||
        !RegExp(r'^[0-9]{14}$').hasMatch(cae) ||
        !fiscalDate.hasMatch(expiresOn)) {
      throw const ArcaProtocolException(
        'ARCA no confirmó un CAE válido para la factura.',
      );
    }
    return (cae: cae, expiresOn: expiresOn);
  }

  Future<XmlElement> consult({
    required int pointOfSale,
    required int documentType,
    required int number,
  }) async {
    const operation = 'FECompConsultar';
    final response = (await call(operation, {
      'FeCompConsReq': {
        'CbteTipo': documentType,
        'CbteNro': number,
        'PtoVta': pointOfSale,
      },
    })).requireChild('${operation}Result');
    _throwServiceErrors(operation, response);
    return response.requireChild('ResultGet');
  }

  Future<BigInt> creditedCents({
    required int creditPoint,
    required CreditNoteReference invoice,
    required int through,
  }) async {
    final totals = await creditedTotals(
      creditPoint: creditPoint,
      through: through,
      creditType: creditNoteTypes[invoice.documentType]!,
    );
    if (totals.containsKey(invoice) && totals[invoice] == null) {
      throw const ArcaProtocolException(
        'Una nota anterior acredita varias facturas. ARCA no indicó cuánto corresponde a esta factura.',
      );
    }
    return totals[invoice] ?? BigInt.zero;
  }

  Future<Map<CreditNoteReference, BigInt?>> creditedTotals({
    required int creditPoint,
    required int through,
    int creditType = 13,
  }) async {
    final invoiceType = creditSourceTypes[creditType]!;
    final notes = _creditNotesByPoint.putIfAbsent((
      creditPoint,
      creditType,
    ), () => []);
    // ARCA numbers this series consecutively. Cache the immutable prefix and
    // consult newly authorized numbers, including notes not yet saved in Drive.
    while (notes.length < through) {
      final number = notes.length + 1;
      final note = await consult(
        pointOfSale: creditPoint,
        documentType: creditType,
        number: number,
      );
      final amount = Money.tryParse(note.fieldText('ImpTotal') ?? '');
      if (note.fieldText('CbteTipo') != '$creditType' ||
          int.tryParse(note.fieldText('PtoVta') ?? '') != creditPoint ||
          int.tryParse(note.fieldText('CbteDesde') ?? '') != number ||
          int.tryParse(note.fieldText('CbteHasta') ?? '') != number ||
          !RegExp(r'^[0-9]{14}$')
              .hasMatch(note.fieldText('CodAutorizacion') ?? '') ||
          amount == null) {
        throw const ArcaProtocolException(
          'ARCA devolvió una nota de crédito que no se pudo verificar.',
        );
      }
      final invoices = <CreditNoteReference>[];
      for (final linked
          in note.child('CbtesAsoc')?.childElements ?? const <XmlElement>[]) {
        if (linked.fieldText('Tipo') != '$invoiceType') continue;
        final point = int.tryParse(linked.fieldText('PtoVta') ?? '');
        final number = int.tryParse(linked.fieldText('Nro') ?? '');
        final issuer = linked.fieldText('Cuit');
        if (point == null || number == null) {
          throw const ArcaProtocolException(
            'Una nota de crédito contiene una referencia inválida.',
          );
        }
        if (issuer == null || issuer.isEmpty || issuer == cuit) {
          invoices.add((
            documentType: invoiceType,
            pointOfSale: point,
            number: number,
          ));
        }
      }
      // Another caller may have filled this position while the request was in flight.
      if (notes.length < number)
        notes.add((cents: amount.cents, invoices: invoices));
    }
    final totals = <CreditNoteReference, BigInt?>{};
    for (final note in notes.take(through)) {
      final invoices = note.invoices.toSet();
      for (final invoice in invoices) {
        if (invoices.length != 1) {
          totals[invoice] = null;
        } else {
          totals.update(
            invoice,
            (previous) => previous == null ? null : previous + note.cents,
            ifAbsent: () => note.cents,
          );
        }
      }
    }
    return totals;
  }
}

final class WsfexClient {
  WsfexClient(this.wsaa, this.cuit) {
    _validateCuit(cuit);
  }

  final WsaaClient wsaa;
  final String cuit;

  /// Covers the operations exposed by the official export WSDL.
  Future<XmlElement> call(
    String operation, [
    Map<String, Object?> parameters = const {},
  ]) => _callBilling(wsaa, ArcaService.wsfex, cuit, operation, parameters);
}

Future<XmlElement> _callBilling(
  WsaaClient wsaa,
  ArcaService service,
  String cuit,
  String operation,
  Map<String, Object?> parameters,
) async {
  final contract = arcaSoapContracts[service]!;
  final inputType = contract.operations[operation]?.inputType;
  final needsAuth =
      inputType != null &&
      contract.types[inputType]!.any((field) => field.name == 'Auth');
  if (!needsAuth) return wsaa.soap.call(service, operation, parameters);
  final ticket = await wsaa.ticket(service);
  return wsaa.soap.call(service, operation, {
    ...parameters,
    'Auth': ticket.wsfeAuth(cuit),
  });
}

final class ArcaPadronClient implements PadronService {
  ArcaPadronClient(this.wsaa, this.cuit) {
    _validateCuit(cuit);
  }

  final WsaaClient wsaa;
  final String cuit;

  @override
  bool get simulated => false;

  @override
  Future<List<Client>> findByDni(String dni) async {
    if (!_dniPattern.hasMatch(dni)) {
      throw ArgumentError('El DNI debe tener 7 u 8 dígitos.');
    }
    final auth = (await wsaa.ticket(ArcaService.padronA13)).padronAuth(cuit);
    final response = await wsaa.soap.call(
      ArcaService.padronA13,
      'getIdPersonaListByDocumento',
      {...auth, 'documento': dni},
    );
    final entries = response.child('idPersonaListReturn')?.childElements ?? [];
    final ids = {
      for (final element in entries)
        if (element.name.local == 'idPersona' &&
            element.innerText.trim().isNotEmpty)
          element.innerText.trim(),
    };
    wsaa.soap.trace?.call(
      'Padrón A13: DNI devolvió ${ids.length} identidades.',
    );
    return [for (final id in ids) await _person(id, auth)];
  }

  @override
  Future<List<Client>> findByTaxId(String taxId) async {
    _validateCuit(taxId);
    final auth = (await wsaa.ticket(ArcaService.padronA13)).padronAuth(cuit);
    return [await _person(taxId, auth)];
  }

  Future<XmlElement> constancia(String taxId) async {
    _validateCuit(taxId);
    final auth = (await wsaa.ticket(ArcaService.padronA5)).padronAuth(cuit);
    return wsaa.soap.call(ArcaService.padronA5, 'getPersona_v2', {
      ...auth,
      'idPersona': taxId,
    });
  }

  Future<Client?> fiscalIdentity(String taxId) async {
    final person = (await constancia(taxId))
        .child('personaReturn')
        ?.child('datosGenerales');
    if (person == null || person.fieldText('idPersona') != taxId) return null;
    final personType = _padronPersonType(person);
    final firstName = person.fieldText('nombre');
    final lastName = person.fieldText('apellido');
    final personal = _join([firstName, lastName], ' ');
    final name = _padronClientName(person, personType, personal);
    if (name.trim().isEmpty) return null;
    final address = _domicileAddress(person.child('domicilioFiscal'));
    return Client(
      id: taxId,
      taxId: taxId,
      name: name,
      firstName: personType == ClientPersonType.company ? null : firstName,
      lastName: personType == ClientPersonType.company ? null : lastName,
      personType: personType,
      address: address,
    );
  }

  Future<String?> fiscalAddress(String taxId) async {
    final person = (await constancia(taxId))
        .child('personaReturn')
        ?.child('datosGenerales');
    if (person?.fieldText('idPersona') != taxId) return null;
    final address = _domicileAddress(person?.child('domicilioFiscal'));
    return address.isEmpty ? null : address;
  }

  Future<int?> _unambiguousReceiverVatId(String taxId) async {
    final person = (await constancia(taxId)).requireChild('personaReturn');
    if (person.child('errorConstancia') case final error?) {
      final description = error.fieldText('error')?.toLowerCase() ?? '';
      if (description.contains('no registra apellido y/o nombre')) {
        throw _MissingReceiverName();
      }
      throw const ArcaProtocolException(
        'ARCA informó un error en la constancia del receptor.',
      );
    }
    if (person.child('errorRegimenGeneral') != null ||
        person.child('errorMonotributo') != null) {
      throw const ArcaProtocolException(
        'ARCA devolvió datos incompletos sobre la inscripción fiscal del receptor.',
      );
    }
    final identity = person.child('datosGenerales');
    if (identity?.fieldText('idPersona') != taxId) {
      return null;
    }
    final ids = {
      for (final tax
          in person.child('datosRegimenGeneral')?.childElements ??
              const <XmlElement>[])
        if (tax.name.local == 'impuesto' &&
            tax.fieldText('estadoImpuesto') == 'AC' &&
            const {'30', '32'}.contains(tax.fieldText('idImpuesto')))
          tax.fieldText('idImpuesto'),
    };
    if (person.child('datosMonotributo') case final monotributo?) {
      final taxes = monotributo.childElements.where(
        (tax) =>
            tax.name.local == 'impuesto' &&
            tax.fieldText('estadoImpuesto') == 'AC',
      );
      final category = monotributo.child('categoriaMonotributo');
      final label = category?.fieldText('descripcionCategoria') ?? '';
      final regularCategory = RegExp(
        r'^[A-K]\s+(?:LOCACIONES DE SERVICIOS|VENTA DE COSAS MUEBLES)$',
        caseSensitive: false,
      ).hasMatch(label);
      if (identity?.fieldText('estadoClave') == 'ACTIVO' &&
          ids.isEmpty &&
          category?.fieldText('idImpuesto') == '20' &&
          regularCategory &&
          taxes.length == 1 &&
          taxes.single.fieldText('idImpuesto') == '20' &&
          taxes.single.fieldText('descripcionImpuesto') == 'MONOTRIBUTO') {
        return 6;
      }
      return null;
    }
    if (ids.length != 1) return null;
    return ids.single == '30' ? 1 : 4;
  }

  Future<Client> _person(String id, Map<String, Object?> auth) async {
    final response = await wsaa.soap.call(ArcaService.padronA13, 'getPersona', {
      ...auth,
      'idPersona': id,
    });
    final person = response.child('personaReturn')?.child('persona');
    if (person == null) {
      wsaa.soap.trace?.call('Padrón A13: la respuesta no contiene persona.');
      throw const ArcaProtocolException(
        'El servicio de Padrón A13 no devolvió una ficha.',
      );
    }
    final key = person.fieldText('idPersona');
    final personType = _padronPersonType(person);
    final firstName = person.fieldText('nombre');
    final lastName = person.fieldText('apellido');
    final name = _join([firstName, lastName], ' ');
    final fullName = _padronClientName(person, personType, name);
    if (key != id || !_cuitPattern.hasMatch(id) || fullName.isEmpty) {
      wsaa.soap.trace?.call(
        'Padrón A13: ficha incompleta (identidad coincidente: ${key == id}; nombre presente: ${fullName.isNotEmpty}).',
      );
      throw const ArcaProtocolException(
        'El padrón devolvió una identidad incompleta.',
      );
    }
    final domicile = person.childElements
        .where(
          (node) =>
              node.name.local == 'domicilio' &&
              node.fieldText('tipoDomicilio') == 'FISCAL',
        )
        .firstOrNull;
    final address = _domicileAddress(domicile);
    wsaa.soap.trace?.call(
      'Padrón A13: ficha validada (domicilio fiscal presente: ${address.isNotEmpty}).',
    );
    return Client(
      id: id,
      taxId: id,
      name: fullName,
      firstName: personType == ClientPersonType.company ? null : firstName,
      lastName: personType == ClientPersonType.company ? null : lastName,
      personType: personType,
      address: address.isEmpty ? null : address,
    );
  }
}

ClientPersonType? _padronPersonType(XmlElement person) =>
    switch (person.fieldText('tipoPersona')?.trim().toUpperCase()) {
      'FISICA' || 'FÍSICA' => ClientPersonType.individual,
      'JURIDICA' || 'JURÍDICA' => ClientPersonType.company,
      _ => null,
    };

String _padronClientName(
  XmlElement person,
  ClientPersonType? type,
  String personalName,
) {
  final legalName = person.fieldText('razonSocial') ?? '';
  return type == ClientPersonType.company || personalName.isEmpty
      ? legalName
      : personalName;
}

String _domicileAddress(XmlElement? domicile) {
  final street = domicile?.fieldText('direccion');
  return _join([
    street == null || street.isEmpty
        ? _join([
            domicile?.fieldText('calle'),
            domicile?.fieldText('numero'),
          ], ' ')
        : street,
    domicile?.fieldText('localidad'),
    domicile?.fieldText('descripcionProvincia'),
    domicile?.fieldText('codigoPostal'),
  ], ', ');
}

final _cuitPattern = RegExp(r'^[0-9]{11}$');
final _dniPattern = RegExp(r'^[0-9]{7,8}$');

void _validateCuit(String value) {
  if (!_cuitPattern.hasMatch(value)) {
    throw ArgumentError('El CUIT debe tener 11 dígitos.');
  }
}

String _join(Iterable<String?> values, String delimiter) =>
    values.nonNulls.where((value) => value.isNotEmpty).join(delimiter);

void _throwServiceErrors(String method, XmlElement response) {
  final errors =
      response
          .child('Errors')
          ?.childElements
          .where((element) => element.name.local == 'Err')
          .toList() ??
      [];
  if (errors.isNotEmpty) {
    throw ArcaServiceException(method, [
      for (final error in errors)
        if (int.tryParse(error.fieldText('Code') ?? '') case final code?) code,
    ]);
  }
}
