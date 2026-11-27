import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'soap_contract.dart';

enum ArcaEnvironment { homologation, production }

final class ArcaProtocolException implements Exception {
  const ArcaProtocolException(this.message);
  final String message;

  @override
  String toString() => message;
}

const _soapNamespace = 'http://schemas.xmlsoap.org/soap/envelope/';

final class ArcaSoapClient {
  const ArcaSoapClient({
    required this.httpClient,
    this.environment = ArcaEnvironment.homologation,
    this.timeout = const Duration(seconds: 20),
    this.trace,
  });

  final http.Client httpClient;
  final ArcaEnvironment environment;
  final Duration timeout;
  final void Function(String)? trace;

  Future<XmlElement> call(
    ArcaService service,
    String method, [
    Map<String, Object?> parameters = const {},
  ]) async {
    final contract = arcaSoapContracts[service]!;
    final operation = contract.operations[method];
    if (operation == null) {
      throw ArgumentError.value(method, 'method', 'Operación SOAP desconocida');
    }
    final builder = XmlBuilder();
    builder.element(
      'soap:Envelope',
      attributes: {
        'xmlns:soap': _soapNamespace,
        'xmlns:svc': operation.namespace,
        'xmlns:xsi': 'http://www.w3.org/2001/XMLSchema-instance',
      },
      nest: () => builder.element(
        'soap:Body',
        nest: () => builder.element(
          'svc:${operation.request}',
          nest: () => _serializeFields(
            builder,
            contract,
            operation.inputType,
            parameters,
            prefix: operation.qualifiedChildren ? 'svc:' : '',
          ),
        ),
      ),
    );

    final request =
        http.Request(
            'POST',
            Uri.parse(switch (environment) {
              ArcaEnvironment.homologation => contract.homologationUrl,
              ArcaEnvironment.production => contract.productionUrl,
            }),
          )
          ..followRedirects = false
          ..headers.addAll({
            'Content-Type': 'text/xml; charset=UTF-8',
            'SOAPAction': '"${operation.soapAction}"',
          })
          ..bodyBytes = utf8.encode(builder.buildDocument().toXmlString());
    final label = 'ARCA ${environment.name} ${service.name}.$method';
    trace?.call('$label: enviando.');
    final http.Response response;
    try {
      response = await _send(request).timeout(timeout);
    } on TimeoutException {
      trace?.call('$label: tiempo agotado.');
      rethrow;
    }

    final success = response.statusCode >= 200 && response.statusCode < 300;
    XmlElement? body;
    try {
      body = parseArcaXml(utf8.decode(response.bodyBytes)).rootElement
          .getElement('Body', namespace: _soapNamespace);
    } on Exception {
      if (success) {
        trace?.call('$label: respuesta XML inválida.');
        rethrow;
      }
    }
    final fault = body?.getElement('Fault', namespace: _soapNamespace);
    if (fault != null) {
      final code = fault.fieldText('faultcode')?.split(':').last;
      final known = _knownFaults.contains(code) ? code : null;
      trace?.call(
        '$label: SOAP Fault ${known ?? "sin código reconocido"} (HTTP ${response.statusCode}).',
      );
      final message = switch (known) {
        'coe.notAuthorized' =>
          'El certificado no tiene autorización para el servicio solicitado.',
        'coe.alreadyAuthenticated' =>
          'ARCA indica que ya hay un ticket vigente para este servicio.',
        'xml.generationTime.invalid' =>
          'ARCA rechazó la hora de la solicitud. Sincronizá la fecha y hora del dispositivo y volvé a intentar.',
        _ => 'ARCA devolvió un SOAP Fault en $method.',
      };
      throw ArcaProtocolException(
        known == null ? message : '$message ($known)',
      );
    }
    if (!success) {
      trace?.call(
        '$label: HTTP ${response.statusCode} sin respuesta SOAP de error.',
      );
      throw ArcaProtocolException(
        'ARCA devolvió HTTP ${response.statusCode} al invocar $method.',
      );
    }
    final result = body?.getElement(
      operation.response,
      namespace: operation.namespace,
    );
    if (result == null) {
      trace?.call('$label: estructura de respuesta inesperada.');
      throw ArcaProtocolException(
        'La respuesta SOAP de $method es inesperada.',
      );
    }
    trace?.call('$label: respuesta SOAP recibida.');
    return result;
  }

  Future<http.Response> _send(http.Request request) async =>
      http.Response.fromStream(await httpClient.send(request));
}

const _knownFaults = {
  'coe.notAuthorized',
  'coe.alreadyAuthenticated',
  'cms.bad',
  'cms.bad.base64',
  'cms.cert.notFound',
  'cms.sign.invalid',
  'cms.cert.expired',
  'cms.cert.invalid',
  'cms.cert.untrusted',
  'xml.bad',
  'xml.source.invalid',
  'xml.destination.invalid',
  'xml.version.notSupported',
  'xml.generationTime.invalid',
  'xml.expirationTime.expired',
  'xml.expirationTime.invalid',
  'wsn.unavailable',
  'wsn.notFound',
  'wsaa.unavailable',
  'wsaa.internalError',
};

void _serializeFields(
  XmlBuilder builder,
  SoapContract contract,
  String type,
  Map<String, Object?> values, {
  required String prefix,
}) {
  final fields = contract.types[type]!;
  for (final key in values.keys) {
    if (!fields.any((field) => field.name == key)) {
      throw ArgumentError('Campo SOAP desconocido: $key.');
    }
  }

  for (final field in fields) {
    if (!values.containsKey(field.name)) {
      if (field.optional) continue;
      throw ArgumentError('Falta el campo SOAP ${field.name}.');
    }
    final value = values[field.name];
    if (field.repeated) {
      if (value is! List || (value.isEmpty && !field.optional)) {
        throw ArgumentError('El campo SOAP ${field.name} requiere una lista.');
      }
      for (final entry in value) {
        _serializeField(builder, contract, field, entry, prefix);
      }
    } else {
      _serializeField(builder, contract, field, value, prefix);
    }
  }
}

void _serializeField(
  XmlBuilder builder,
  SoapContract contract,
  SoapField field,
  Object? value,
  String prefix,
) {
  final name = '$prefix${field.name}';
  if (value == null) {
    if (!field.nillable) {
      throw ArgumentError('El campo SOAP ${field.name} no admite nulos.');
    }
    builder.element(name, attributes: {'xsi:nil': 'true'});
  } else if (field.type.startsWith('xsd:')) {
    builder.element(name, nest: _scalar(field, value));
  } else if (value is Map<String, Object?>) {
    builder.element(
      name,
      nest: () => _serializeFields(
        builder,
        contract,
        field.type,
        value,
        prefix: prefix,
      ),
    );
  } else {
    throw ArgumentError('El campo SOAP ${field.name} requiere un objeto.');
  }
}

String _scalar(SoapField field, Object value) {
  final text = value.toString();
  final valid = switch (field.type) {
    'xsd:string' => value is String,
    'xsd:short' => _fitsSigned(text, 16),
    'xsd:int' => _fitsSigned(text, 32),
    'xsd:long' => _fitsSigned(text, 64),
    'xsd:decimal' || 'xsd:double' => _decimal.hasMatch(text),
    'xsd:date' => _date.hasMatch(text),
    'xsd:dateTime' => text.contains('T') && DateTime.tryParse(text) != null,
    _ => false,
  };
  if (!valid) throw ArgumentError('Valor SOAP inválido para ${field.name}.');
  return text;
}

bool _fitsSigned(String text, int bits) {
  final value = BigInt.tryParse(text, radix: 10);
  if (value == null) return false;
  final limit = BigInt.one << (bits - 1);
  return value >= -limit && value < limit;
}

final _decimal = RegExp(r'^-?[0-9]+(?:\.[0-9]+)?$');
final _date = RegExp(
  r'^[0-9]{4}-[0-9]{2}-[0-9]{2}(?:Z|[+-][0-9]{2}:[0-9]{2})?$',
);

XmlDocument parseArcaXml(String xml) {
  if (xml.contains('<!DOCTYPE')) {
    throw const ArcaProtocolException(
      'ARCA devolvió una declaración XML inesperada.',
    );
  }
  try {
    return XmlDocument.parse(xml);
  } on XmlException {
    throw const ArcaProtocolException('ARCA devolvió XML inválido.');
  }
}

extension ArcaXmlElement on XmlElement {
  XmlElement? child(String localName) => childElements
      .where((element) => element.name.local == localName)
      .firstOrNull;

  String? fieldText(String localName) => child(localName)?.innerText.trim();

  XmlElement requireChild(String localName) =>
      child(localName) ??
      (throw ArcaProtocolException('Falta el campo SOAP $localName.'));
}
