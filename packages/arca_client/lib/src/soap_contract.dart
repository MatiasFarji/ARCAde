part 'soap_contracts.g.dart';

enum ArcaService {
  wsaa(null),
  wsfe('wsfe'),
  wsfex('wsfex'),
  padronA5('ws_sr_constancia_inscripcion'),
  padronA13('ws_sr_padron_a13');

  const ArcaService(this.ticketService);

  final String? ticketService;
}

final class SoapContract {
  const SoapContract({
    required this.homologationUrl,
    required this.productionUrl,
    required this.operations,
    required this.types,
  });

  final String homologationUrl;
  final String productionUrl;
  final Map<String, SoapOperation> operations;
  final Map<String, List<SoapField>> types;
}

final class SoapOperation {
  const SoapOperation(
    this.request,
    this.response,
    this.namespace,
    this.soapAction,
    this.inputType,
    this.outputType,
    this.qualifiedChildren,
  );

  final String request;
  final String response;
  final String namespace;
  final String soapAction;
  final String inputType;
  final String outputType;
  final bool qualifiedChildren;
}

final class SoapField {
  const SoapField(
    this.name,
    this.type, {
    this.optional = false,
    this.repeated = false,
    this.nillable = false,
  });

  final String name;
  final String type;
  final bool optional;
  final bool repeated;
  final bool nillable;
}
