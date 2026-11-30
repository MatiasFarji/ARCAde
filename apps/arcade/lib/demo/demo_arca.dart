import 'dart:convert';

import 'package:arca_client/arca_client.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'demo_drive.dart';
import 'demo_identity.dart';
import 'demo_examples.dart';
import 'demo_storage.dart';

bool demoGeneralRegime(String cuit) => cuit.startsWith('3');

final class DemoArca {
  DemoArca(this.document);

  final DemoDocument document;

  Future<http.StreamedResponse> respond(http.BaseRequest request) async {
    final envelope = XmlDocument.parse(
      await request.finalize().bytesToString(utf8),
    );
    final body = _child(envelope.rootElement, 'Body')!;
    final input = body.childElements.single;
    final endpoint = arcaSoapContracts.values
        .where((contract) => contract.productionUrl == request.url.toString())
        .firstOrNull;
    final operation = endpoint?.operations.values
        .where((operation) => operation.request == input.name.local)
        .firstOrNull;
    if (operation == null) return demoResponse('', status: 404);
    final name = input.name.local;
    final cuit = _field(_child(input, 'Auth'), 'Cuit');
    final target = _field(input, 'idPersona');
    final point = _field(input, 'PtoVta');
    final type = _field(input, 'CbteTipo');

    final result = switch (name) {
      'loginCms' =>
        '<loginCmsReturn>${const HtmlEscape().convert(_ticket())}</loginCmsReturn>',
      'getPersona' =>
        '<personaReturn><persona>${_person(target)}'
            '<domicilio><tipoDomicilio>FISCAL</tipoDomicilio>${_address()}</domicilio>'
            '</persona></personaReturn>',
      'getPersona_v2' =>
        '<personaReturn><datosGenerales>${_person(target)}'
            '<estadoClave>ACTIVO</estadoClave><domicilioFiscal>${_address()}</domicilioFiscal>'
            '</datosGenerales>${_taxes(target)}</personaReturn>',
      'getIdPersonaListByDocumento' => _byDni(_field(input, 'documento')),
      'FEParamGetPtosVenta' =>
        '<ResultGet><PtoVenta><Nro>1</Nro>'
            '<EmisionTipo>CAE - MONOTRIBUTO</EmisionTipo><Bloqueado>N</Bloqueado></PtoVenta>'
            '<PtoVenta><Nro>2</Nro><EmisionTipo>CAE</EmisionTipo><Bloqueado>N</Bloqueado>'
            '</PtoVenta></ResultGet>',
      'FEParamGetCondicionIvaReceptor' => _vat(_field(input, 'ClaseCmp')),
      'FECompUltimoAutorizado' => await document.access(
        (values) =>
            '<PtoVta>$point</PtoVta><CbteTipo>$type</CbteTipo>'
            '<CbteNro>${_series(values, cuit, point, type).length}</CbteNro>',
      ),
      'FECAESolicitar' => await _issue(input, cuit),
      'FECompConsultar' => await _consult(input, cuit),
      _ => null,
    };
    if (result == null) return demoResponse('', status: 404);
    final businessResult = name.startsWith('FE')
        ? '<${name}Result>$result</${name}Result>'
        : result;
    return demoResponse(
      '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/">'
      '<soap:Body><svc:${operation.response} xmlns:svc="${operation.namespace}">'
      '$businessResult</svc:${operation.response}></soap:Body></soap:Envelope>',
      contentType: 'text/xml',
    );
  }

  static String _ticket() =>
      '<loginTicketResponse><header><expirationTime>'
      '${DateTime.now().toUtc().add(const Duration(minutes: 5)).toIso8601String()}'
      '</expirationTime></header><credentials><token>demo</token><sign>demo</sign>'
      '</credentials></loginTicketResponse>';

  static String _person(String cuit) =>
      '<idPersona>${const HtmlEscape().convert(cuit)}</idPersona><razonSocial>'
      '${demoCustomerName(cuit)}</razonSocial>';

  static String _address() =>
      '<direccion>Calle de Prueba 100</direccion><localidad>Ciudad Demo</localidad>';

  static String _taxes(String cuit) => demoGeneralRegime(cuit)
      ? '<datosRegimenGeneral><impuesto><idImpuesto>30</idImpuesto>'
            '<estadoImpuesto>AC</estadoImpuesto></impuesto></datosRegimenGeneral>'
      : '<datosMonotributo><categoriaMonotributo><idImpuesto>20</idImpuesto>'
            '<descripcionCategoria>A LOCACIONES DE SERVICIOS</descripcionCategoria>'
            '</categoriaMonotributo><impuesto><idImpuesto>20</idImpuesto><estadoImpuesto>AC</estadoImpuesto>'
            '<descripcionImpuesto>MONOTRIBUTO</descripcionImpuesto></impuesto></datosMonotributo>';

  static String _byDni(String dni) {
    final identities =
        [
              for (final prefix in ['20', '27', '23', '24'])
                '$prefix${dni.padLeft(8, '0')}',
            ]
            .where(RegExp(r'^[0-9]{10}$').hasMatch)
            .map((value) => '$value${demoCuitDigit(value)}');
    return '<idPersonaListReturn>'
        '${identities.where(isDemoCuit).take(1).map((cuit) => '<idPersona>$cuit</idPersona>').join()}'
        '</idPersonaListReturn>';
  }

  static String _vat(String invoiceClass) {
    final options = switch (invoiceClass) {
      'A' => {1: 'IVA Responsable Inscripto', 6: 'Responsable Monotributo'},
      'B' => {
        4: 'IVA Sujeto Exento',
        5: 'Consumidor Final',
        7: 'Sujeto No Categorizado',
      },
      'C' => {
        1: 'IVA Responsable Inscripto',
        4: 'IVA Sujeto Exento',
        5: 'Consumidor Final',
        6: 'Responsable Monotributo',
        7: 'Sujeto No Categorizado',
      },
      _ => <int, String>{},
    };
    return '<ResultGet>${options.entries.map((option) => '<CondicionIvaReceptor><Id>${option.key}</Id><Desc>${option.value}</Desc>'
        '<Cmp_Clase>$invoiceClass</Cmp_Clase></CondicionIvaReceptor>').join()}</ResultGet>';
  }

  Future<String> _issue(XmlElement input, String cuit) {
    final request = _child(input, 'FeCAEReq')!;
    final header = _child(request, 'FeCabReq')!;
    final detail = _child(_child(request, 'FeDetReq'), 'FECAEDetRequest')!;
    final point = _field(header, 'PtoVta');
    final type = _field(header, 'CbteTipo');
    final number = int.parse(_field(detail, 'CbteDesde'));
    final headerFields =
        '<Cuit>$cuit</Cuit><PtoVta>$point</PtoVta><CbteTipo>$type</CbteTipo><CantReg>1</CantReg>';
    final detailFields = [
      for (final field in [
        'CbteDesde',
        'CbteHasta',
        'DocTipo',
        'DocNro',
        'Concepto',
      ])
        '<$field>${_field(detail, field)}</$field>',
    ].join();
    return document.access((values) {
      final key = '$cuit/$point/$type';
      final series = _series(values, cuit, point, type);
      if (number != series.length + 1) {
        return '<FeCabResp>$headerFields<Resultado>R</Resultado></FeCabResp>'
            '<FeDetResp><FECAEDetResponse>$detailFields<Resultado>R</Resultado>'
            '<Observaciones><Obs><Code>10016</Code></Obs></Observaciones>'
            '</FECAEDetResponse></FeDetResp>';
      }
      final cae = '00${number.toString().padLeft(12, '0')}';
      final expiry = DateTime.now()
          .add(const Duration(days: 10))
          .toIso8601String()
          .substring(0, 10)
          .replaceAll('-', '');
      final fields = detail.childElements.map(_unqualified).join();
      values[key] = [
        ...series,
        '<PtoVta>$point</PtoVta><CbteTipo>$type</CbteTipo>$fields'
            '<Resultado>A</Resultado><CodAutorizacion>$cae</CodAutorizacion><FchVto>$expiry</FchVto>',
      ];
      return '<FeCabResp>$headerFields<Resultado>A</Resultado></FeCabResp>'
          '<FeDetResp><FECAEDetResponse>$detailFields<Resultado>A</Resultado>'
          '<CAE>$cae</CAE><CAEFchVto>$expiry</CAEFchVto></FECAEDetResponse></FeDetResp>';
    }, write: true);
  }

  Future<String> _consult(XmlElement input, String cuit) {
    final request = _child(input, 'FeCompConsReq');
    final point = _field(request, 'PtoVta');
    final type = _field(request, 'CbteTipo');
    final number = int.tryParse(_field(request, 'CbteNro')) ?? 0;
    return document.access((values) {
      final series = _series(values, cuit, point, type);
      return number > 0 && number <= series.length
          ? '<ResultGet>${series[number - 1]}</ResultGet>'
          : '<Errors><Err><Code>602</Code><Msg>Comprobante demo no encontrado</Msg></Err></Errors>';
    });
  }

  static List<dynamic> _series(
    Map<String, dynamic> values,
    String cuit,
    String point,
    String type,
  ) => values['$cuit/$point/$type'] as List? ?? const [];

  static XmlElement? _child(XmlElement? element, String name) => element
      ?.childElements
      .where((node) => node.name.local == name)
      .firstOrNull;

  static String _field(XmlElement? element, String name) =>
      _child(element, name)?.innerText ?? '';

  static String _unqualified(XmlElement element) {
    final name = element.name.local;
    final contents = element.childElements.isEmpty
        ? const HtmlEscape().convert(element.innerText)
        : element.childElements.map(_unqualified).join();
    return '<$name>$contents</$name>';
  }
}
